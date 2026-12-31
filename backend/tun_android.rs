// SPDX-FileCopyrightText: 2026 amurcanov
// SPDX-FileCopyrightText: 2026 luminescq
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//! [FOCSQ] Приём TUN FileDescriptor от Android `VpnService` через abstract UDS (`SCM_RIGHTS`).

use anyhow::{Result, bail};
use std::fs::File;
use tokio_util::sync::CancellationToken;

#[cfg(unix)]
pub struct FdReceiver {
    listener: tokio::io::unix::AsyncFd<std::os::fd::OwnedFd>,
}

#[cfg(unix)]
impl FdReceiver {
    pub fn bind(name: &str) -> Result<Self> {
        use nix::errno::Errno;
        use nix::sys::socket::{
            AddressFamily, Backlog, SockFlag, SockType, UnixAddr, bind, listen, socket,
        };
        use std::os::fd::AsRawFd;

        let addr = UnixAddr::new_abstract(name.as_bytes())?;
        for attempt in 0..30 {
            let listener = socket(
                AddressFamily::Unix,
                SockType::Stream,
                SockFlag::SOCK_CLOEXEC | SockFlag::SOCK_NONBLOCK,
                None,
            )?;
            match bind(listener.as_raw_fd(), &addr) {
                Ok(()) => {
                    listen(&listener, Backlog::new(8)?)?;
                    return Ok(Self {
                        listener: tokio::io::unix::AsyncFd::new(listener)?,
                    });
                }
                Err(Errno::EADDRINUSE) if attempt < 29 => {
                    std::thread::sleep(std::time::Duration::from_millis(100));
                    continue;
                }
                Err(err) => return Err(err.into()),
            }
        }
        bail!("Не удалось забиндить abstract UDS {name}: адрес занят");
    }

    pub async fn receive(&self, cancel: &CancellationToken) -> Result<File> {
        use nix::{
            cmsg_space,
            errno::Errno,
            sys::socket::{ControlMessageOwned, MsgFlags, accept, recvmsg, send},
        };
        use std::{
            io::IoSliceMut,
            os::fd::{AsFd, AsRawFd, FromRawFd, OwnedFd},
        };
        use tokio::io::unix::AsyncFd;

        loop {
            let connection = loop {
                tokio::select! {
                    _ = cancel.cancelled() => bail!("Ожидание TUN FD отменено"),
                    ready = self.listener.readable() => {
                        let mut ready = match ready {
                            Ok(r) => r,
                            Err(_) => {
                                tokio::time::sleep(std::time::Duration::from_millis(50)).await;
                                continue;
                            }
                        };
                        match accept(self.listener.get_ref().as_raw_fd()) {
                            Ok(descriptor) => {
                                let descriptor = unsafe { OwnedFd::from_raw_fd(descriptor) };
                                if let Err(error) = configure_nonblocking(descriptor.as_fd()) {
                                    crate::log_error!(
                                        "[ОШИБКА] Не удалось перевести TUN FD (UDS accept) в nonblocking: {error}"
                                    );
                                }
                                break descriptor;
                            }
                            Err(Errno::EAGAIN) => ready.clear_ready(),
                            Err(Errno::EINTR) | Err(Errno::ECONNABORTED) => {
                                continue;
                            }
                            Err(_) => {
                                ready.clear_ready();
                                tokio::time::sleep(std::time::Duration::from_millis(50)).await;
                                continue;
                            }
                        }
                    }
                }
            };

            let connection = match AsyncFd::new(connection) {
                Ok(c) => c,
                Err(_) => continue,
            };

            let mut data = [0u8; 1];
            let mut got_file = None;
            'conn: loop {
                tokio::select! {
                    _ = cancel.cancelled() => bail!("Приём TUN FD отменён"),
                    ready = connection.readable() => {
                        let mut ready = match ready {
                            Ok(r) => r,
                            Err(_) => break 'conn,
                        };
                        let mut slices = [IoSliceMut::new(&mut data)];
                        let mut ancillary = cmsg_space!([std::os::fd::RawFd; 4]);
                        match recvmsg::<nix::sys::socket::UnixAddr>(
                            connection.get_ref().as_raw_fd(),
                            &mut slices,
                            Some(&mut ancillary),
                            MsgFlags::empty(),
                        ) {
                            Ok(message) => {
                                if message.bytes == 0 {
                                    break 'conn;
                                }
                                let controls = match message.cmsgs() {
                                    Ok(controls) => controls,
                                    Err(error) => {
                                        crate::log_error!(
                                            "[ОШИБКА] Управляющие сообщения TUN FD повреждены: {error}"
                                        );
                                        break 'conn;
                                    }
                                };
                                let mut owned: Vec<OwnedFd> = Vec::new();
                                for control in controls {
                                    if let ControlMessageOwned::ScmRights(descriptors) = control {
                                        for descriptor in descriptors {
                                            if descriptor >= 0 {
                                                owned.push(unsafe {
                                                    OwnedFd::from_raw_fd(descriptor)
                                                });
                                            }
                                        }
                                    }
                                }
                                let mut received = owned.into_iter();
                                let descriptor = received.next();
                                drop(received);
                                if let Some(descriptor) = descriptor {
                                    let file = File::from(descriptor);
                                    if let Err(error) = configure_nonblocking(file.as_fd()) {
                                        crate::log_error!(
                                            "[ОШИБКА] Не удалось перевести TUN FD (SCM_RIGHTS) в nonblocking: {error}"
                                        );
                                    }
                                    let _ = send(
                                        connection.get_ref().as_raw_fd(),
                                        &[1],
                                        MsgFlags::MSG_NOSIGNAL,
                                    );
                                    got_file = Some(file);
                                    break 'conn;
                                }
                                ready.clear_ready();
                            }
                            Err(Errno::EAGAIN) => ready.clear_ready(),
                            Err(Errno::EINTR) => continue,
                            Err(_) => break 'conn,
                        }
                    }
                }
            }

            if let Some(file) = got_file {
                return Ok(file);
            }
        }
    }
}

#[cfg(unix)]
fn configure_nonblocking(descriptor: std::os::fd::BorrowedFd<'_>) -> Result<()> {
    use std::os::fd::AsRawFd;

    let descriptor = descriptor.as_raw_fd();
    let status = unsafe { libc::fcntl(descriptor, libc::F_GETFL) };
    if status == -1
        || unsafe { libc::fcntl(descriptor, libc::F_SETFL, status | libc::O_NONBLOCK) } == -1
        || unsafe { libc::fcntl(descriptor, libc::F_SETFD, libc::FD_CLOEXEC) } == -1
    {
        return Err(std::io::Error::last_os_error().into());
    }
    Ok(())
}

#[cfg(not(unix))]
pub struct FdReceiver;

#[cfg(not(unix))]
impl FdReceiver {
    pub fn bind(_name: &str) -> Result<Self> {
        bail!("TUN FD transport is available only on Android and Unix")
    }

    pub async fn receive(&self, _cancel: &CancellationToken) -> Result<File> {
        bail!("TUN FD transport is available only on Android and Unix")
    }
}
