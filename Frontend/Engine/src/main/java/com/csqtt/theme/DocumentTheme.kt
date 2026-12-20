package com.csqtt.theme

import android.graphics.BitmapFactory
import androidx.activity.compose.BackHandler
import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.draw.scale
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.BlurEffect
import androidx.compose.ui.graphics.TileMode
import androidx.compose.ui.graphics.layer.drawLayer
import androidx.compose.ui.graphics.rememberGraphicsLayer
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.IntOffset
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.unit.dp
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.compose.ui.window.DialogWindowProvider
import androidx.compose.ui.platform.LocalView
import androidx.core.view.WindowCompat
import java.io.File
import kotlinx.coroutines.withContext
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import org.w3c.dom.Element
import kotlin.math.*

/** Only renders documents; the host supplies capabilities and app state. */
@Composable
fun DocumentTheme(
    pack: ThemePack,
    state: Map<String, Any?>,
    invoke: suspend (String, Map<String, Any?>) -> Any?,
    startDialog: String? = null,
    dismissStartDialog: () -> Unit = {},
) {
    val root = remember(pack) { ThemeArchive.parse(pack.xml).documentElement }
    val dark = when (state["theme"]) {
        "dark" -> true
        "system" -> isSystemInDarkTheme()
        else -> false
    }
    val style = remember(root, dark) { Skin(root.children().firstOrNull { it.tagName == "style" }, dark) }
    val normal = themeFont(pack, style.font)
    val heading = themeFont(pack, style.headingFont)
    val view = LocalView.current
    SideEffect {
        val window = (view.context as? android.app.Activity)?.window
        if(window!=null) {
            val controller=WindowCompat.getInsetsController(window,view)
            controller.isAppearanceLightStatusBars = !dark
            controller.isAppearanceLightNavigationBars = !dark
            if (android.os.Build.VERSION.SDK_INT >= 29) window.isNavigationBarContrastEnforced = false
        }
    }
    val ctx = remember(pack) { DocumentState(root) }
    val scope = rememberCoroutineScope()
    val logData = (state["logs"] as? List<*>)?.filter {
        (it as? Map<*, *>)?.get("category") !in ctx.hiddenLogs
    }.orEmpty()
    val base = state + ctx.loaded.toMap() + mapOf(
        "page" to ctx.page, "settingsPage" to (ctx.page == "settings"),
        "field" to (ctx.local.toMap()+ctx.form.toMap()), "logs" to logData,
        "serversEmpty" to (!truth(resolve("panelServers.servers", ctx.loaded.toMap())) &&
            !truth(resolve("server.host", ctx.loaded.toMap()))),
        "noLogs" to !truth(state["logs"]),
        "noServerHost" to ctx.form["host"]?.toString().isNullOrBlank(),
        "incomingLink" to (ctx.form["link"] ?: state["incomingLink"]),
        "logErrorsEnabled" to ("ERR" !in ctx.hiddenLogs),
        "logWarningsEnabled" to ("WARN" !in ctx.hiddenLogs),
        "logInfoEnabled" to ("INFO" !in ctx.hiddenLogs),
        "blackRulesSelected" to !truth(ctx.form["white"]),
        "appRuleSummary" to "Настроить исключения",
        "ipRuleSummary" to "Настроить адреса",
        "domainRuleSummary" to "Настроить домены"
    )
    suspend fun loadData(name: String): Any? {
        val result = invoke("load",mapOf("name" to name))
        ctx.loaded[name] = result
        return result
    }
    fun open(dest: String, data: Map<String,Any?> = emptyMap(), anchor:Rect? = null) {
        val def = root.children().find { it.tagName == "dialog" && it.attr("id") == dest } ?: return
        ctx.error = null
        ctx.form.putAll(data)
        ctx.anchor = anchor
        ctx.dialog = dest
        val load = def.attr("load")
        if (load.isNotEmpty()) scope.launch {
            try {
                val result = invoke("load", mapOf("name" to load, "slot" to data["slot"]))
                if (ctx.dialog != dest) return@launch
                ctx.loaded[load] = result
                (result as? Map<*, *>)?.forEach { (k, v) ->
                    if (k is String && v != null && (v is String || v is Number || v is Boolean)) ctx.form.putIfAbsent(k, v)
                }
            } catch (e: CancellationException) { throw e }
            catch (e: Exception) { ctx.error = e.message ?: "Не удалось загрузить данные" }
        }
    }
    LaunchedEffect(startDialog) {
        if (startDialog != null) { open(startDialog, mapOf("link" to state["incomingLink"])); dismissStartDialog() }
    }
    LaunchedEffect(ctx.page) {
        val screen = root.children().find { it.tagName == "screen" && it.attr("id") == ctx.page }
        screen?.attr("load")?.split(',')?.map(String::trim)?.filter(String::isNotEmpty)?.forEach { name ->
            try { loadData(name) } catch(e: CancellationException) { throw e }
            catch(e: Exception) { ctx.error=e.message }
        }
    }
    val tabs = root.children().firstOrNull { it.tagName == "tabs" }?.children()
        ?.filter { it.tagName == "tab" && visible(it, base) }.orEmpty()
    val current = tabs.indexOfFirst { it.attr("id") == ctx.page }.coerceAtLeast(0)
    val pager = rememberPagerState(initialPage = current) { tabs.size.coerceAtLeast(1) }
    LaunchedEffect(pager.settledPage, tabs) {
        if (tabs.any { it.attr("id") == ctx.page }) {
            tabs.getOrNull(pager.settledPage)?.let { ctx.page = it.attr("id") }
        }
    }
    fun close() {
        ctx.dialog = null; ctx.error = null; ctx.anchor = null
        ctx.loaded.remove("profile")
        ctx.form.keys.filter { it in setOf("password","passphrase","privateKey","pin","link","url","json") }.forEach { ctx.form.remove(it) }
    }
    fun jump(dest: String) {
        if (root.children().none { it.tagName == "screen" && it.attr("id") == dest }) return
        val index = tabs.indexOfFirst { it.attr("id") == dest }
        ctx.page = dest
        if (index >= 0) scope.launch { pager.scrollToPage(index) }
    }
    fun action(node: Element, data: Map<String, Any?>, overrideValue: Any? = null) {
        val op = node.attr("action"); if (op.isBlank()) return
        val name = node.attr("key")
        val target = value(node.attr("target"), data).toString()
        when (op) {
            "navigate" -> jump(target)
            "back" -> if(ctx.dialog != null) close() else jump(ctx.home)
            "dialog" -> {
                val fields = mutableMapOf<String,Any?>()
                for(i in 0 until node.attributes.length) {
                    val attr=node.attributes.item(i)
                    if(attr.nodeName.startsWith("arg-")) fields[attr.nodeName.removePrefix("arg-")]=value(attr.nodeValue,data)
                }
                ctx.form.clear(); open(target,fields,ctx.anchors[node])
            }
            "close" -> close()
            "toggleLocal" -> ctx.local[name] = !truth(ctx.local[name])
            "setLocal" -> ctx.form[name] = value(node.attr("value"),data)
            "listToggle" -> {
                val k=label(name,data)
                val entry=value(node.attr("value"),data)?.toString().orEmpty()
                if(k.isNotBlank() && entry.isNotBlank()) {
                    val items=itemsOf(ctx.form[k]?.toString().orEmpty()).toMutableSet()
                    if(!items.add(entry)) items.remove(entry)
                    ctx.form[k]=items.joinToString(",")
                }
            }
            "logs.filter" -> if (target in ctx.hiddenLogs) ctx.hiddenLogs.remove(target) else ctx.hiddenLogs.add(target)
            "profile.edit" -> {
                val slot=value(node.attr("arg-slot"),data)
                if (slot != null) { ctx.form.clear(); open(target,mapOf("slot" to slot)) }
            }
            else -> scope.launch {
                if (ctx.busy) return@launch
                ctx.busy = true
                ctx.error = null
                try {
                    val args = mutableMapOf<String, Any?>()
                    for (n in 0 until node.attributes.length) {
                        val a = node.attributes.item(n)
                        if (a.nodeName.startsWith("arg-")) args[a.nodeName.removePrefix("arg-")] = value(a.nodeValue, data)
                    }
                    if (name.isNotBlank()) args.putIfAbsent("key", name)
                    if (target.isNotBlank()) args.putIfAbsent("target", target)
                    if (overrideValue != null || node.hasAttribute("value")) args["value"] = overrideValue ?: value(node.attr("value"), data)
                    val result = if (op=="load") loadData(target)
                        else invoke(op,args)
                    if(op=="profile.clipboard" && result is String) {
                        ctx.form.clear(); ctx.form["link"]=result; open("importProfile")
                    }
                    if (result != null) ctx.loaded[node.attr("result").ifBlank { op }] = result
                    if (node.attr("close") == "true") close()
                    node.attr("reload").split(',').map(String::trim).filter(String::isNotEmpty).forEach { loadData(it) }
                    if (op=="panel.login") ctx.form.remove("password")
                    if (op=="panel.open" || op=="panel.logout") ctx.form.remove("panelRelay")
                    if (node.attr("navigate").isNotBlank()) jump(node.attr("navigate"))
                } catch (e: CancellationException) { throw e }
                catch (e: Exception) { ctx.error = e.message ?: "Не удалось выполнить действие" }
                finally { ctx.busy = false }
            }
        }
    }
    val bitmaps = remember(pack) { HashMap<String, androidx.compose.ui.graphics.ImageBitmap?>() }
    val render = RenderState(pack, style, ctx, normal, heading, bitmaps, ::action)
    val modal = root.children().find { it.tagName == "dialog" && it.attr("id") == ctx.dialog }
    val popup = modal?.takeIf { it.attr("presentation") == "popover" && ctx.anchor != null }
    val backdrop = rememberGraphicsLayer()
    val blurSurface = rememberGraphicsLayer()
    val density = LocalDensity.current
    BackHandler(ctx.page != ctx.home || ctx.dialog != null || pack.id != "main") {
        when {
            ctx.dialog != null -> close()
            ctx.page == "about" -> jump("settings")
            ctx.page == "panel" -> jump("deploy")
            ctx.page != ctx.home -> jump(ctx.home)
            else -> scope.launch { invoke("theme.select",mapOf("id" to "main")) }
        }
    }
    MaterialTheme(colorScheme = if (dark) darkColorScheme(primary = style.accent, surface = style.surface, onSurface = style.text)
        else lightColorScheme(primary = style.accent, surface = style.surface, onSurface = style.text),
        typography = if (normal != null) Typography(bodyLarge=TextStyle(fontFamily=normal,fontSize=16.sp),
            bodyMedium=TextStyle(fontFamily=normal,fontSize=14.sp)) else Typography()) {
        BoxWithConstraints(Modifier.fillMaxSize()) {
        val widthPx=with(density){maxWidth.toPx()}
        val heightPx=with(density){maxHeight.toPx()}
        Column(Modifier.fillMaxSize().drawWithContent {
            if(popup==null) drawContent()
            else {
                backdrop.record { this@drawWithContent.drawContent() }
                drawLayer(backdrop)
            }
        }.background(style.background).safeDrawingPadding()) {
            root.children().filter { it.tagName == "header" }.forEach { Node(it, base, render) }
            val inTabs = tabs.any { it.attr("id") == ctx.page }
            Box(Modifier.weight(1f).fillMaxWidth()) {
                if (inTabs) HorizontalPager(pager, Modifier.fillMaxSize()) { ix ->
                    val id = tabs.getOrNull(ix)?.attr("id") ?: ctx.page
                    Screen(root, id, base + ("page" to id), render)
                } else Screen(root, ctx.page, base, render)
            }
            if (ctx.dialog == null) ctx.error?.let { Text(it, color = style.error, modifier = Modifier.padding(12.dp)) }
            if (inTabs && tabs.isNotEmpty()) {
                val bar = root.children().first { it.tagName == "tabs" }
                val shape = RoundedCornerShape(bar.num("radius",32f).dp)
                Row(Modifier.fillMaxWidth().padding(start=bar.num("marginX",0f).dp,end=bar.num("marginX",0f).dp,top=8.dp,bottom=bar.num("marginBottom",8f).dp).height(bar.num("height",60f).dp)
                    .clip(shape).background(style.color(bar.attr("bg"), style.surface))
                    .then(if(bar.attr("border").isNotBlank()) Modifier.border(1.dp,style.color(bar.attr("border"),style.subtle),shape) else Modifier)
                    .padding(horizontal=bar.num("padding",0f).dp),
                    verticalAlignment = Alignment.CenterVertically) {
                    tabs.forEach { tab -> Column(
                        Modifier.weight(1f).fillMaxHeight().semantics { contentDescription=tab.attr("name") }.clickable { jump(tab.attr("id")) },
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.Center
                    ) {
                        val color = if (tab.attr("id") == ctx.page) style.accent else style.subtle
                        val picked = tab.attr("id") == ctx.page
                        Box(Modifier.fillMaxSize(.88f).clip(RoundedCornerShape(32.dp)).background(
                            if(picked) style.color("navSelected",style.surface) else Color.Transparent),
                            contentAlignment=Alignment.Center) {
                            if(bar.attr("labels")=="false") Glyph(tab.attr("icon"),color,24f,render,tab.attr("src"))
                            else Column(horizontalAlignment=Alignment.CenterHorizontally) {
                                Glyph(tab.attr("icon"), color, 19f, r = render, src = tab.attr("src"))
                                Text(tab.attr("name"), fontSize = 10.sp, color = color, maxLines = 1)
                            }
                        }
                    } }
                }
            }
        }
        if (popup!=null) {
            val rect=requireNotNull(ctx.anchor)
            val uiWidth=popup.num("width",320f).dp.coerceAtMost(maxWidth)
            val menuWidthPx = with(density) { uiWidth.toPx() }
            val posX = (if (popup.attr("align") == "end") rect.right - menuWidthPx
                else rect.center.x - menuWidthPx / 2)
                .coerceIn(0f, (widthPx - menuWidthPx).coerceAtLeast(0f))
            val navBar = WindowInsets.safeDrawing.getBottom(density)
            val usableHeight = heightPx - navBar / 2f
            val menuHeight = with(density) {
                val rows = popup.children().filter { visible(it, base) }
                (rows.sumOf { it.num("height", 36f).toDouble() }.toFloat() +
                    (rows.size - 1).coerceAtLeast(0) * popup.num("gap", 0f) + 2 * popup.num("padding", 4f)).dp.toPx()
            }
            val below = rect.bottom + with(density) { popup.num("offsetY", 16f).dp.toPx() }
            val overflow = (below + menuHeight - usableHeight).coerceAtLeast(0f)
            val posY = if (overflow <= with(density) { 24.dp.toPx() }) below - overflow
                else (rect.top - menuHeight).coerceAtLeast(WindowInsets.safeDrawing.getTop(density).toFloat())
            val shape=RoundedCornerShape(popup.num("radius",20f).dp)
            val tint=style.color(popup.attr("bg"),style.surface)
            val stroke=style.color(popup.attr("border"),style.subtle)
            val sigma=with(density){popup.num("blur",18f).dp.toPx()}
            val strength=popup.attr("opacity").toFloatOrNull()?.takeIf{it.isFinite()}?.coerceIn(.35f,1f) ?: .76f
            Box(Modifier.fillMaxSize().clickable(interactionSource=remember{MutableInteractionSource()},
                indication=null,onClickLabel="Закрыть") { close() })
            Column(Modifier.offset { IntOffset(posX.roundToInt(),posY.roundToInt()) }.width(uiWidth)
                .heightIn(max=with(density){(usableHeight - posY).coerceAtLeast(0f).toDp()}).shadow(popup.num("shadow", 0f).dp,shape,clip=false).clip(shape).drawWithContent {
                    if (android.os.Build.VERSION.SDK_INT >= 31) {
                        blurSurface.renderEffect = BlurEffect(sigma,sigma,TileMode.Clamp)
                        blurSurface.record {
                            translate(-posX.roundToInt().toFloat(),-posY.roundToInt().toFloat()) { drawLayer(backdrop) }
                        }
                        drawLayer(blurSurface)
                        drawRect(tint.copy(alpha=strength))
                    } else drawRect(tint)
                    drawContent()
                }.border(1.dp,stroke,shape).verticalScroll(rememberScrollState()).padding(popup.num("padding",4f).dp),
                verticalArrangement=Arrangement.spacedBy(popup.num("gap",0f).dp)) {
                if(popup.attr("title").isNotEmpty())
                    Text(label(popup.attr("title"),base),color=style.text,fontSize=18.sp)
                ctx.error?.let { Text(it,color=style.error,modifier=Modifier.padding(10.dp)) }
                popup.children().forEach { Node(it,base,render) }
            }
        } else modal?.let {
                val sheet = it.attr("presentation") == "sheet"
                Dialog(onDismissRequest = ::close, properties = DialogProperties(usePlatformDefaultWidth = !sheet)) {
                    val dialogView = LocalView.current
                    SideEffect {
                        if(sheet) (dialogView.parent as? DialogWindowProvider)?.window?.setGravity(android.view.Gravity.BOTTOM)
                    }
                    val sheetShape = RoundedCornerShape(it.num("radius", 24f).dp)
                    val pad = it.num("padding", 18f)
                    Column(Modifier.fillMaxWidth().heightIn(max = 680.dp).clip(sheetShape)
                        .background(style.color(it.attr("bg"), style.surface))
                        .then(if (it.attr("border").isNotBlank()) Modifier.border(1.dp,
                            style.color(it.attr("border"), style.subtle), sheetShape) else Modifier)
                        .verticalScroll(rememberScrollState())
                        .padding(start = pad.dp, end = pad.dp, top = it.num("paddingTop", pad).dp,
                            bottom = it.num("paddingBottom", pad).dp),
                        verticalArrangement = Arrangement.spacedBy(it.num("gap", 8f).dp)) {
                        if (it.attr("title").isNotEmpty()) {
                            if (it.attr("chrome") == "sheet") {
                                Box(Modifier.align(Alignment.CenterHorizontally).width(36.dp).height(4.dp)
                                    .clip(RoundedCornerShape(4.dp)).background(style.subtle.copy(alpha = .35f)))
                                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                                    Text(label(it.attr("title"), base), Modifier.weight(1f), color = style.text,
                                        fontSize = 20.sp, fontWeight = FontWeight.Bold, fontFamily = normal)
                                    IconButton(onClick = ::close, modifier = Modifier.size(44.dp).border(1.dp,
                                        style.color("outline", style.subtle), RoundedCornerShape(50))) {
                                        Text("×", fontSize = 28.sp, color = style.text,
                                            modifier = Modifier.semantics { contentDescription = "Закрыть" })
                                    }
                                }
                            } else Text(label(it.attr("title"), base), fontSize = 20.sp, color = style.text,
                                fontWeight = FontWeight.Bold, fontFamily = normal)
                        }
                        ctx.error?.let { fault -> Text(fault, color = style.error) }
                        it.children().forEach { child -> Node(child, base, render) }
                    }
                }
            }
        }
    }
}

private class DocumentState(root: Element) {
    val home = root.children().firstOrNull { it.tagName == "screen" }?.attr("id").orEmpty()
    var page by mutableStateOf(home)
    var dialog by mutableStateOf<String?>(null)
    var error by mutableStateOf<String?>(null)
    var busy by mutableStateOf(false)
    var anchor by mutableStateOf<Rect?>(null)
    val anchors = mutableMapOf<Element,Rect>()
    val local = mutableStateMapOf<String, Any?>()
    val form = mutableStateMapOf<String, Any?>()
    val hiddenLogs = mutableStateListOf<String>()
    val loaded = mutableStateMapOf<String, Any?>()
}
private class RenderState(val pack: ThemePack, val skin: Skin, val doc: DocumentState, val normal:FontFamily?, val heading:FontFamily?,
    val bitmaps: MutableMap<String,androidx.compose.ui.graphics.ImageBitmap?>,
    val act: (Element, Map<String,Any?>, Any?) -> Unit)
private class Skin(private val e: Element?, private val dark: Boolean) {
    private fun palette(name: String, fallback: Color) =
        hex(e?.attr(if (dark) "dark" + name.replaceFirstChar { it.uppercase() } else name).orEmpty(), fallback)
    val background = palette("background", if (dark) Color(0xff141517) else Color(0xffeeedf0))
    val surface = palette("surface", if (dark) Color(0xff252529) else Color.White)
    val text = palette("text", if (dark) Color(0xfff0eff0) else Color(0xff18191c))
    val accent = palette("accent", Color(0xff8fd98b))
    val subtle = palette("subtle", if (dark) Color(0xffadadb2) else Color(0xff66666e))
    val error = palette("error", Color(0xffc44249))
    val font = e?.attr("font").orEmpty()
    val headingFont = e?.attr("headingFont").orEmpty()
    fun color(key:String, fallback:Color):Color = when(key) {
        "background" -> background; "surface" -> surface; "text" -> text; "accent" -> accent
        "subtle" -> subtle; "error" -> error; "transparent" -> Color.Transparent
        else -> palette(key,hex(key,fallback))
    }
}
private fun hex(input: String, fallback: Color): Color {
    if (!input.matches(Regex("#(?:[0-9a-fA-F]{6}|[0-9a-fA-F]{8})"))) return fallback
    return Color(android.graphics.Color.parseColor(input))
}
private fun Element.attr(name: String): String = getAttribute(name)
private fun Element.textWeight():FontWeight = FontWeight(attr("textWeight").toIntOrNull()?.coerceIn(100,900)
    ?: if(attr("bold")=="true") 700 else 400)
private fun Element.num(name: String, default: Float): Float =
    attr(name).toFloatOrNull()?.takeIf { it.isFinite() }?.coerceIn(0f, 900f) ?: default
private fun Element.children(): List<Element> = (0 until childNodes.length).mapNotNull { childNodes.item(it) as? Element }
private val binding = Regex("\\{([A-Za-z0-9_.-]+)\\}")
private fun resolve(key: String, data: Map<String,Any?>): Any? {
    if (data.containsKey(key)) return data[key]
    return key.split('.').fold(data as Any?) { obj, part -> (obj as? Map<*, *>)?.get(part) }
}
private fun label(text: String, data:Map<String,Any?>): String =
    binding.replace(text) { resolve(it.groupValues[1],data)?.toString().orEmpty() }
private fun value(text: String, data:Map<String,Any?>): Any? =
    binding.matchEntire(text)?.let { return resolve(it.groupValues[1],data) } ?: label(text,data)
private fun truth(v:Any?):Boolean = when(v) {
    null -> false; is Boolean -> v; is Number -> v.toDouble() != 0.0
    is Collection<*> -> v.isNotEmpty(); else -> v.toString() !in setOf("", "false", "0")
}
private fun itemsOf(value:String) = value.split(',', '\n', '\r').map(String::trim).filter(String::isNotEmpty)
private fun visible(e:Element,data:Map<String,Any?>):Boolean = condition(e.attr("when"),data)
private fun condition(expression:String,data:Map<String,Any?>):Boolean {
    val exp = expression.removeSurrounding("{","}").trim()
    if (exp.isEmpty()) return true
    return exp.split('|').any { alternative ->
        alternative.split('&').all { condition ->
            val t = condition.trim()
            val neg = t.startsWith("!")
            val expression=t.removePrefix("!")
            if ('~' in expression) {
                val list=resolve(expression.substringBefore('~'),data)?.toString().orEmpty()
                val needle=resolve(expression.substringAfter('~'),data)?.toString()
                return@all (needle in itemsOf(list)) != neg
            }
            val pair = expression.split('=',limit=2)
            val actual = resolve(pair[0],data)
            val match = if (pair.size == 2) actual?.toString() == pair[1] else truth(actual)
            match != neg
        }
    }
}
private fun Element.layout(prefix: Modifier): Modifier {
    var m = prefix
    val width = attr("width"); val height = attr("height")
    if (width in setOf("fill","match","100%")) m = m.fillMaxWidth() else if (width.isNotBlank()) m = m.width(num("width",40f).dp)
    if (height in setOf("fill","match","100%")) m = m.fillMaxHeight() else if (height.isNotBlank()) m = m.height(num("height",40f).dp)
    if(hasAttribute("maxHeight")) m = m.heightIn(max=num("maxHeight",200f).dp)
    return m
}
@Composable private fun Screen(root:Element,id:String,data:Map<String,Any?>,r:RenderState) {
    root.children().firstOrNull { it.tagName == "screen" && it.attr("id") == id }?.let { node ->
        key(id) { Node(node,data,r,Modifier.fillMaxSize()) }
    }
}
@Composable private fun Node(e:Element,data:Map<String,Any?>,r:RenderState,base:Modifier=Modifier) {
    if (!visible(e,data)) return
    val selected = e.attr("selected").isNotBlank() && condition(e.attr("selected"), data)
    val color = if (selected) e.attr("selectedColor").ifBlank { e.attr("color") } else e.attr("color")
    val elementColor = r.skin.color(color, r.skin.text)
    val key = e.attr("key")
    val pad = e.num("padding", 0f)
    val gap = e.num("gap", 0f).dp
    val shape = RoundedCornerShape(e.num("radius", 16f).dp)
    val bg = if (selected)
        e.attr("selectedBg").ifBlank { "navSelected" } else e.attr("bg")
    val outline=e.attr("border")
    val m = e.layout(base).then(if (bg.isNotEmpty()) Modifier.clip(shape).background(r.skin.color(bg,r.skin.surface)) else Modifier)
        .then(if (outline.isNotBlank()) Modifier.border(e.num("borderWidth",1f).dp,r.skin.color(outline,r.skin.subtle),shape) else Modifier)
    val action = e.attr("action")
    val interactive = if (action.isNotBlank() && e.tagName in setOf("card","box","row","icon","image","text")) {
        m.clip(shape).clickable(enabled=!r.doc.busy && !truth(resolve(e.attr("disabledWhen"),data)),onClickLabel=label(e.attr("description"),data).ifBlank{null}) { r.act(e,data,null) }
    } else m
    val content = interactive.padding(horizontal = e.num("paddingX",pad).dp, vertical = e.num("paddingY",pad).dp)
    val children = e.children().filter { visible(it,data) }
    val halign = when (e.attr("align")) { "center" -> Alignment.CenterHorizontally; "end" -> Alignment.End; else -> Alignment.Start }
    when(e.tagName) {
        "screen","header","column","div","card","scroll" -> {
            val card = if (e.tagName == "card" && bg.isEmpty()) {
                val cardPad = e.num("padding", 12f)
                interactive.fillMaxWidth().clip(shape).background(r.skin.surface)
                    .padding(horizontal = e.num("paddingX", cardPad).dp, vertical = e.num("paddingY", cardPad).dp)
            } else content
            val scroll = if (e.tagName == "scroll") card.verticalScroll(rememberScrollState()) else card
            Column(scroll, horizontalAlignment=halign, verticalArrangement=Arrangement.spacedBy(gap)) {
                children.forEach { c ->
                    val weight = c.num("weight",0f)
                    val cm = if (weight > 0f && e.tagName != "scroll") Modifier.weight(weight) else Modifier
                    Node(c,data,r,cm)
                }
            }
        }
        "row" -> Row(content, verticalAlignment = when(e.attr("valign")) {
            "top" -> Alignment.Top; "bottom" -> Alignment.Bottom; else -> Alignment.CenterVertically
        },horizontalArrangement = when(e.attr("justify")) {
            "between" -> Arrangement.SpaceBetween; "center" -> Arrangement.spacedBy(gap,Alignment.CenterHorizontally)
            "end" -> Arrangement.spacedBy(gap,Alignment.End); else -> Arrangement.spacedBy(gap)
        }) { children.forEach {
            val weight=it.num("weight",0f)
            Node(it,data,r,if(weight>0f) Modifier.weight(weight) else Modifier)
        } }
        "box" -> Box(content, contentAlignment=when(e.attr("align")){
            "start"-> Alignment.CenterStart; "end"-> Alignment.CenterEnd; "top"->Alignment.TopCenter; "bottom"->Alignment.BottomCenter; else->Alignment.Center
        }) { children.forEach { Node(it,data,r) } }
        "spacer","space" -> Spacer(content)
        "text" -> Text(label(e.attr("text").ifBlank{ e.textContent.trim() },data),modifier=content,color=elementColor,
            fontSize=e.num("size",14f).sp,fontWeight=e.textWeight(),
            letterSpacing=e.num("tracking",0f).sp,
            lineHeight=if(e.hasAttribute("lineHeight")) e.num("lineHeight",20f).sp else androidx.compose.ui.unit.TextUnit.Unspecified,
            maxLines = e.attr("maxLines").toIntOrNull()?.coerceAtLeast(1) ?: Int.MAX_VALUE,
            overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis,
            textAlign = if (e.attr("align") == "center") androidx.compose.ui.text.style.TextAlign.Center else null,
            fontFamily=when(e.attr("font")) { "mono"->FontFamily.Monospace; "heading"->r.heading; else->r.normal })
        "icon" -> Box(content,contentAlignment=Alignment.Center) { Glyph(e.attr("icon").ifBlank{e.attr("name")},elementColor,e.num("size",22f),r,e.attr("src")) }
        "image" -> {
            val path = e.attr("src")
            val bitmap = remember(r.pack,path) { r.bitmaps.getOrPut(path) { r.pack.assets[path]?.let(::decode) } }
            if(bitmap!=null) Image(bitmap,label(e.attr("label"),data).ifBlank { null },content,contentScale=ContentScale.Fit,
                colorFilter=e.attr("tint").takeIf(String::isNotBlank)?.let { ColorFilter.tint(r.skin.color(it,elementColor)) })
        }
        "repeat" -> {
            val items = resolve(e.attr("items").removeSurrounding("{","}"),data) as? Iterable<*>
            var index = 0
            val query=label(e.attr("search"),data).trim()
            val keys=e.attr("searchKeys").split(',').map(String::trim).filter(String::isNotEmpty)
            items?.asSequence()?.filter { item ->
                condition(e.attr("filter"),data + ("item" to item)) &&
                    (query.isBlank() || keys.any { (item as? Map<*,*>)?.get(it).toString().contains(query,ignoreCase=true) })
            }?.take(256)?.forEach { item ->
                children.forEach { Node(it,data + mapOf("item" to item,"index" to index),r) }; index++
            }
        }
        "button" -> {
            val text = label(e.attr("text").ifBlank{e.attr("label")},data)
            val desc=label(e.attr("description"),data).ifBlank { text }
            val widget = e.attr("widget").ifBlank { e.attr("icon") }
            val buttonContent=content.then(if(e.attr("action")=="dialog") Modifier.onGloballyPositioned { r.doc.anchors[e]=it.boundsInRoot() } else Modifier).then(if(desc.isNotBlank()) Modifier.semantics { contentDescription=desc } else Modifier)
            val active = !r.doc.busy && (e.attr("disabledWhen").isEmpty() || !truth(resolve(e.attr("disabledWhen"),data)))
            if (widget == "sun" || widget == "flower") {
                val size=e.num("size",188f)
                Box(buttonContent.size(size.dp).clip(RoundedCornerShape(50)).clickable(enabled=active,onClickLabel=desc) { r.act(e,data,null) },
                    contentAlignment=Alignment.Center) { Sun(size, data, r, e) }
            } else {
                val actionMod=buttonContent.clip(shape).clickable(enabled=active,onClickLabel=desc) { r.act(e,data,null) }
                    .defaultMinSize(minHeight=36.dp).padding(horizontal=e.num("inset",8f).dp)
                Row(actionMod,verticalAlignment=Alignment.CenterVertically,horizontalArrangement = Arrangement.spacedBy(6.dp,
                        if (e.attr("justify") == "start") Alignment.Start else Alignment.CenterHorizontally)) {
                    val iconColor = if (active) elementColor else elementColor.copy(alpha = .4f)
                    if(widget.isNotEmpty()) Glyph(widget,iconColor,e.num("iconSize",20f),r,e.attr("src"))
                    if (e.attr("leadingChildren") == "true") children.forEach { Node(it, data, r) }
                    if(text.isNotEmpty()) Text(text,color=elementColor,fontSize=e.num("size",14f).sp,fontWeight=e.textWeight(),
                        fontFamily=if(e.attr("font")=="heading") r.heading else r.normal)
                    if (e.attr("leadingChildren") != "true") children.forEach { Node(it, data, r) }
                }
            }
        }
        "switch","checkbox" -> {
            val default = if(e.hasAttribute("value")) value(e.attr("value"),data) else null
            val raw = r.doc.form[key] ?: resolve(key,data) ?: default
            if (e.attr("action").isBlank()) LaunchedEffect(key,default) {
                if(key !in r.doc.form && default!=null) r.doc.form[key]=truth(default)
            }
            val checked = truth(raw)
            val toggleEnabled=!r.doc.busy && !truth(resolve(e.attr("disabledWhen"),data))
            val change: (Boolean)->Unit = { v ->
                if(e.attr("action").isBlank()) r.doc.form[key]=v else r.act(e,data,v)
            }
            Row(content.fillMaxWidth(), verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.SpaceBetween){
                Text(label(e.attr("text").ifBlank{e.attr("label")},data), color=elementColor,modifier=Modifier.weight(1f),fontSize=e.num("size",14f).sp,fontFamily=r.normal)
                if (e.tagName=="checkbox") Checkbox(checked,change,enabled=toggleEnabled) else Switch(checked, change, enabled = toggleEnabled, colors = SwitchDefaults.colors(
                    checkedThumbColor = r.skin.background, checkedTrackColor = r.skin.accent,
                    uncheckedThumbColor = r.skin.subtle, uncheckedTrackColor = r.skin.color("navSelected", r.skin.surface),
                    uncheckedBorderColor = Color.Transparent))
            }
        }
        "field" -> {
            val default = value(e.attr("value"),data)?.toString()
            LaunchedEffect(key,default) { if(key !in r.doc.form && default!=null) r.doc.form[key]=default }
            val filled = e.attr("appearance") == "filled"
            val secret = e.attr("secret") == "true"
            var reveal by remember { mutableStateOf(false) }
            val keyboard = KeyboardOptions(keyboardType = when {
                secret -> KeyboardType.Password
                e.attr("type") == "number" || e.attr("keyboard") == "number" -> KeyboardType.Number
                e.attr("type") == "uri" -> KeyboardType.Uri
                else -> KeyboardType.Text
            })
            val fieldLabel = label(e.attr("label"), data)
            val fieldValue = (r.doc.form[key] ?: default)?.toString().orEmpty()
            val change: (String) -> Unit = { if (it.length <= 65536) r.doc.form[key] = it }
            val singleLine = e.attr("multiline") != "true"
            val lines = if (singleLine) 1 else e.num("lines", 3f).toInt().coerceIn(1, 8)
            val visual = if (secret && !reveal) PasswordVisualTransformation() else VisualTransformation.None
            if (filled) {
                val container = r.skin.color("navSelected", r.skin.surface)
                TextField(fieldValue, change, content.fillMaxWidth(), singleLine = singleLine,
                    minLines = lines, shape = shape, keyboardOptions = keyboard, visualTransformation = visual,
                    textStyle = TextStyle(fontFamily = r.normal, fontSize = 16.sp),
                    placeholder = { Text(fieldLabel, color = r.skin.subtle, maxLines = 1,
                        overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis) },
                    trailingIcon = if (secret && singleLine) {
                        { IconButton(onClick = { reveal = !reveal }, modifier = Modifier.semantics {
                            contentDescription = if (reveal) "Скрыть пароль" else "Показать пароль"
                        }) {
                            val icon = if (reveal) "hide" else "eye"
                            Glyph(icon, r.skin.subtle, 22f, r, "assets/icons/$icon.png")
                        } }
                    } else null,
                    colors = TextFieldDefaults.colors(focusedContainerColor = container,
                        unfocusedContainerColor = container, focusedIndicatorColor = Color.Transparent,
                        unfocusedIndicatorColor = Color.Transparent))
            } else {
                OutlinedTextField(fieldValue, change, content.fillMaxWidth(), label = { Text(fieldLabel) },
                    singleLine = singleLine, minLines = lines, visualTransformation = visual, keyboardOptions = keyboard)
            }
        }
        "divider" -> HorizontalDivider(content)
    }
}

@Composable private fun themeFont(pack:ThemePack,path:String):FontFamily? {
    val context=LocalContext.current
    val family by produceState<FontFamily?>(null,pack,path) {
        val bytes=pack.assets[path] ?: return@produceState
        value=withContext(Dispatchers.IO) {
            runCatching {
                val dir=File(context.cacheDir,"theme-fonts").apply{mkdirs()}
                val name=java.security.MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }
                val file=File(dir, name + "." + path.substringAfterLast('.'))
                if(!file.isFile) file.writeBytes(bytes)
                FontFamily(listOf(400, 500, 600, 700, 800).map { Font(file, weight=FontWeight(it)) })
            }.getOrNull()
        }
    }
    return family
}
private fun decode(bytes:ByteArray): androidx.compose.ui.graphics.ImageBitmap? {
    val opts=BitmapFactory.Options().apply { inJustDecodeBounds=true }
    BitmapFactory.decodeByteArray(bytes,0,bytes.size,opts)
    if(opts.outWidth !in 1..4096 || opts.outHeight !in 1..4096 || opts.outWidth.toLong()*opts.outHeight>4_194_304L) return null
    return BitmapFactory.decodeByteArray(bytes,0,bytes.size)?.asImageBitmap()
}
@Composable private fun Glyph(name:String,color:Color,size:Float,r:RenderState,src:String) {
    val bitmap=remember(r.pack,src) { r.bitmaps.getOrPut(src) { r.pack.assets[src]?.let(::decode) } }
    if(bitmap!=null) {
        Image(bitmap,null,Modifier.size(size.dp),colorFilter=ColorFilter.tint(color))
        return
    }
    val glyph=when(name){
        "house","home" -> "⌂"; "terminal","logs" -> ">_"; "cloud","servers" -> "☁"; "routing" -> "⇄"; "settings" -> "⚙"
        "arrow_left","back" -> "‹"; "plus","add" -> "+"; "menu","more" -> "•••"; "trash","delete" -> "♜"
        "qr","scan" -> "▦"; "check" -> "✓"; "chevron_down" -> "⌄"; "chevron_right" -> "›"; "flame" -> "♨"
        "up" -> "⌃"; "down" -> "⌄"; "speed" -> "◴"; "edit" -> "✎"; "link","external" -> "↗"; "close","x" -> "×"; "download","import" -> "↓"; "export" -> "↑"; "copy" -> "▣"; "refresh" -> "⟳"; "help" -> "ⓘ"; "eye" -> "◉"; "hide" -> "⊘"
        else -> name.take(3)
    }
    Text(glyph,color=color,fontSize=size.sp,fontWeight=FontWeight.Bold,maxLines=1)
}
@Composable private fun Sun(size:Float, data:Map<String,Any?>, r:RenderState, e:Element) {
    val skin = r.skin
    val online=truth(data["running"]); val starting=truth(data["starting"])
    val cycle=if(starting || online) rememberInfiniteTransition(label="shape") else null
    val phase=if(cycle!=null) {
        val state by cycle.animateFloat(0f,1f,infiniteRepeatable(tween(if(starting) 2100 else 2000, easing=if(starting) LinearEasing else FastOutSlowInEasing),
            if(starting) RepeatMode.Restart else RepeatMode.Reverse),label="phase")
        state
    } else 0f
    val transformed=Modifier.size(size.dp).rotate(if(starting) phase*360f else 0f).scale(if(online) 1f+phase*.06f else 1f)
    val mask=e.attr("src")
    val asset=remember(r.pack,mask){r.bitmaps.getOrPut(mask) { r.pack.assets[mask]?.let(::decode) }}
    val color=if(online || starting) skin.color("sunActive",skin.accent) else skin.color("sun",skin.surface)
    if(asset!=null) Image(asset,null,transformed,colorFilter=ColorFilter.tint(color), contentScale=ContentScale.Fit)
    else Canvas(transformed) {
        val shape=Path()
        val mid=Offset(this.size.width/2,this.size.height/2)
        val maxR=this.size.minDimension*.48f
        for(i in 0..240){
            val a=i*PI/120; val rad=maxR*(.91f+.08f*cos(a*12).toFloat())
            val x=mid.x+rad*cos(a).toFloat();val y=mid.y+rad*sin(a).toFloat()
            if(i==0) shape.moveTo(x,y) else shape.lineTo(x,y)
        }
        shape.close()
        drawPath(shape,color)
    }
    val glyph=e.attr(if(online) "stopSrc" else "playSrc")
    val glyphBitmap=remember(r.pack,glyph){r.bitmaps.getOrPut(glyph) { r.pack.assets[glyph]?.let(::decode) }}
    if(glyphBitmap!=null) Image(glyphBitmap,null,Modifier.size(size.dp),
        colorFilter=ColorFilter.tint(skin.color("sunGlyph",skin.text)),contentScale=ContentScale.Fit)
    else Text(if(online) "■" else "▶",fontSize=(size*.19).sp,color=skin.color("sunGlyph",skin.text))
}
