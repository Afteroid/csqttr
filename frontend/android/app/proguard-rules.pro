-keep class net.schmizz.sshj.** { *; }
-dontwarn net.schmizz.sshj.**
-keep class org.bouncycastle.** { *; }
-dontwarn org.bouncycastle.**
-keep class org.slf4j.** { *; }
-dontwarn org.slf4j.**
-keep class net.i2p.crypto.eddsa.** { *; }
-dontwarn net.i2p.crypto.eddsa.**
-dontwarn sun.security.x509.**
-dontwarn com.hierynomus.**
-keep class csqttr.quic.amurcanov.** { *; }
-keepclassmembers class csqttr.quic.amurcanov.** {
    @android.webkit.JavascriptInterface <methods>;
}
