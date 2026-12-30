package com.ritalai.app.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.ArrowDownward
import androidx.compose.material.icons.outlined.ArrowUpward
import androidx.compose.material.icons.outlined.DeleteOutline
import androidx.compose.material.icons.outlined.Edit
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.ritalai.app.core.localization.L10n
import com.ritalai.app.core.model.CustomPrompt
import com.ritalai.app.core.model.MenuItem
import com.ritalai.app.data.RitalSettings
import com.ritalai.app.data.ToolPlace
import com.ritalai.app.data.choicesOf
import com.ritalai.app.data.customPrompt
import com.ritalai.app.data.hasInstruction
import com.ritalai.app.data.isOff
import com.ritalai.app.data.placeOf
import com.ritalai.app.data.toolInstruction
import com.ritalai.app.data.toolKey
import com.ritalai.app.data.toolTitle
import com.ritalai.app.data.toolsIn
import com.ritalai.app.data.withChoice
import com.ritalai.app.data.withPlace
import com.ritalai.app.data.withToolEdited
import com.ritalai.app.data.withToolMoved
import com.ritalai.app.data.withToolsReset
import com.ritalai.app.data.withoutTool
import com.ritalai.app.ui.MainViewModel
import com.ritalai.app.ui.components.Lucide
import com.ritalai.app.ui.components.PopupField
import com.ritalai.app.ui.components.menuColors
import com.ritalai.app.ui.theme.LocalRitalColors

private const val NEW_TOOL = "+"

/** Every tool of the menu in one list: its place, order, name, instruction and what is inside it. */
@Composable
internal fun ToolsEditor(settings: RitalSettings, vm: MainViewModel, l10n: L10n) {
    val colors = menuColors()
    val danger = LocalRitalColors.current.danger
    var open by rememberSaveable { mutableStateOf("") }
    /** The tool or choice whose name is being edited, and the drafts. */
    var editing by rememberSaveable { mutableStateOf("") }
    var name by rememberSaveable { mutableStateOf("") }
    var text by rememberSaveable { mutableStateOf("") }
    var askReset by rememberSaveable { mutableStateOf(false) }

    fun title(id: String) = settings.toolTitle(id, l10n.toolName(id))
    fun toggle(id: String) {
        open = if (open == id) "" else id
        editing = ""
        name = ""
        text = ""
        askReset = false
    }
    fun edit(id: String) {
        if (editing == id) {
            editing = ""
            return
        }
        val own = settings.customPrompt(id)
        editing = id
        name = own?.title ?: settings.customServiceTitles[toolKey(id)].orEmpty()
        text = own?.instruction ?: settings.toolInstruction(id)
    }

    @Composable
    fun Fields(id: String, saveLabel: String, onSave: () -> Unit) {
        val own = id == NEW_TOOL || settings.customPrompt(id) != null
        Column(Modifier.fillMaxWidth().padding(horizontal = 14.dp).padding(bottom = 8.dp), Arrangement.spacedBy(6.dp)) {
            PopupField(name, { name = it }, if (own) l10n.text("اسم الأداة", "Tool name") else l10n.toolName(id), l10n, Modifier.fillMaxWidth())
            if (own || hasInstruction(id)) {
                PopupField(
                    text,
                    { text = it },
                    if (own) l10n.text("ماذا تفعل بالنص؟", "What should it do with the text?") else l10n.text("تعليمات خاصة بك (اختياري)", "Your own instruction (optional)"),
                    l10n,
                    Modifier.fillMaxWidth(),
                    maxLines = 5,
                )
            }
            TextButton(onClick = onSave, enabled = !own || (name.isNotBlank() && text.isNotBlank())) { Text(saveLabel) }
        }
    }

    @Composable
    fun Editor(id: String) = Fields(id, l10n.save) {
        vm.updateSettings { it.withToolEdited(id, name, text) }
        editing = ""
    }

    @Composable
    fun Details(id: String, first: Boolean, last: Boolean) {
        val place = settings.placeOf(id)
        Row(
            Modifier.padding(8.dp).clip(RoundedCornerShape(11.dp)).background(colors.line).padding(2.dp),
            Arrangement.spacedBy(2.dp),
        ) {
            ToolPlace.entries.forEach { option ->
                Box(
                    Modifier
                        .weight(1f)
                        .height(36.dp)
                        .clip(RoundedCornerShape(9.dp))
                        .background(if (option == place) colors.bg else Color.Transparent)
                        .clickable(role = Role.RadioButton) { vm.updateSettings { it.withPlace(id, option) } },
                    Alignment.Center,
                ) {
                    val label = when (option) {
                        ToolPlace.MENU -> l10n.text("القائمة", "Menu")
                        ToolPlace.MORE -> l10n.more
                        ToolPlace.HIDDEN -> l10n.text("مخفية", "Hidden")
                    }
                    Text(label, color = if (option == place) colors.text else colors.muted, fontSize = 12.sp)
                }
            }
        }
        if (place != ToolPlace.MENU && settings.toolsIn(ToolPlace.MENU).size >= MenuItem.LIMIT) {
            Text(
                l10n.text("القائمة ممتلئة. انقل أداة منها أولًا.", "The menu is full. Move a tool out of it first."),
                color = colors.muted,
                fontSize = 11.sp,
                modifier = Modifier.padding(horizontal = 16.dp),
            )
        }
        Row(Modifier.fillMaxWidth().padding(horizontal = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            IconButton(onClick = { vm.updateSettings { it.withToolMoved(id, -1) } }, enabled = !first) {
                Icon(Icons.Outlined.ArrowUpward, l10n.moveUp, Modifier.size(18.dp), if (first) colors.line else colors.text)
            }
            IconButton(onClick = { vm.updateSettings { it.withToolMoved(id, 1) } }, enabled = !last) {
                Icon(Icons.Outlined.ArrowDownward, l10n.moveDown, Modifier.size(18.dp), if (last) colors.line else colors.text)
            }
            IconButton(onClick = { edit(id) }) { Icon(Icons.Outlined.Edit, l10n.edit, Modifier.size(18.dp), colors.text) }
            if (settings.customPrompt(id) != null) {
                IconButton(
                    onClick = {
                        toggle("")
                        vm.updateSettings { it.withoutTool(id) }
                    },
                ) { Icon(Icons.Outlined.DeleteOutline, l10n.delete, Modifier.size(18.dp), danger) }
            }
        }
        if (editing == id) Editor(id)
        choicesOf(id).forEach { choice ->
            Row(Modifier.fillMaxWidth().padding(start = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                IconButton(onClick = { edit(choice) }) {
                    Icon(Icons.Outlined.Edit, "${l10n.edit}: ${title(choice)}", Modifier.size(16.dp), colors.muted)
                }
                Box(Modifier.weight(1f)) {
                    Toggle(title(choice), !settings.isOff(choice)) { on -> vm.updateSettings { it.withChoice(id, choice, on) } }
                }
            }
            if (editing == choice) Editor(choice)
        }
    }

    @Composable
    fun Fold(id: String, label: String, content: @Composable () -> Unit) {
        Line(
            label,
            trailing = { Icon(Lucide.ChevronDown, contentDescription = null, tint = colors.muted, modifier = Modifier.size(16.dp)) },
            onClick = { toggle(id) },
        )
        if (open == id) content()
    }

    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
        ToolPlace.entries.forEach { place ->
            val tools = settings.toolsIn(place)
            if (tools.isEmpty()) return@forEach
            val caption = when (place) {
                ToolPlace.MENU -> l10n.text("في القائمة (${tools.size} من ${MenuItem.LIMIT})", "In the menu (${tools.size} of ${MenuItem.LIMIT})")
                ToolPlace.MORE -> l10n.text("تحت «المزيد»", "Under More")
                ToolPlace.HIDDEN -> l10n.text("مخفية", "Hidden")
            }
            Group(caption) {
                tools.forEachIndexed { index, id ->
                    key(id) { Fold(id, title(id)) { Details(id, index == 0, index == tools.lastIndex) } }
                }
            }
        }
        Group {
            Fold(NEW_TOOL, l10n.text("أداة جديدة", "New tool")) {
                Fields(NEW_TOOL, l10n.add) {
                    val prompt = CustomPrompt(title = name.trim(), instruction = text.trim())
                    vm.updateSettings { it.copy(customPrompts = it.customPrompts + prompt) }
                    toggle("")
                }
            }
            Line(
                if (askReset) {
                    l10n.text("اضغط مرة أخرى للتأكيد. أدواتك الخاصة لن تُحذف.", "Press again to confirm. Your own tools stay.")
                } else {
                    l10n.text("إرجاع الأدوات إلى الوضع الأصلي", "Reset tools to the original")
                },
                onClick = {
                    if (askReset) vm.updateSettings { it.withToolsReset() }
                    askReset = !askReset
                },
            )
        }
    }
}
