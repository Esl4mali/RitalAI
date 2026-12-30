package com.ritalai.app.data

import com.ritalai.app.core.model.CustomPrompt
import com.ritalai.app.core.model.MenuItem
import com.ritalai.app.core.model.WritingAction

/** Where a tool of the menu is shown. */
enum class ToolPlace { MENU, MORE, HIDDEN }

/** The name a tool's own settings are saved under; the full panel shares them. */
fun toolKey(id: String): String = if (id == MenuItem.REPLY.rawValue) WritingAction.SMART_REPLY.rawValue else id

private fun serviceOf(id: String): WritingAction? =
    WritingAction.fromRaw(toolKey(id))?.takeIf { it in WritingAction.customizableServices }

fun choicesOf(id: String): List<String> = MenuItem.fromRaw(id)?.choices.orEmpty()

fun hasInstruction(id: String): Boolean = serviceOf(id) != null || id == "shorter" || id == "bullets"

fun RitalSettings.customPrompt(id: String): CustomPrompt? = customPrompts.firstOrNull { it.id == id }

fun RitalSettings.toolTitle(id: String, standard: String): String =
    customPrompt(id)?.title ?: customServiceTitles[toolKey(id)]?.takeIf { it.isNotBlank() } ?: standard

fun RitalSettings.toolInstruction(id: String): String = customServicePrompts[toolKey(id)].orEmpty().trim()

fun RitalSettings.isOff(id: String): Boolean = serviceOf(id)?.let { it in disabledServices } ?: (id in hiddenTools)

private fun RitalSettings.withOff(id: String, off: Boolean): RitalSettings {
    val service = serviceOf(id)
    return when {
        service != null -> copy(disabledServices = if (off) disabledServices + service else disabledServices - service)
        off -> copy(hiddenTools = hiddenTools + id)
        else -> copy(hiddenTools = hiddenTools - id)
    }
}

/** Every tool in the user's order; new ones come last. */
fun RitalSettings.toolIds(): List<String> {
    val known = MenuItem.entries.map { it.rawValue } + customPrompts.map { it.id }
    return (toolOrder + menuItems + known).distinct().filter { it in known }
}

fun RitalSettings.placeOf(id: String): ToolPlace = when {
    isOff(id) -> ToolPlace.HIDDEN
    id in menuItems -> ToolPlace.MENU
    else -> ToolPlace.MORE
}

fun RitalSettings.toolsIn(place: ToolPlace): List<String> = toolIds().filter { placeOf(it) == place }

fun RitalSettings.visibleChoices(id: String): List<String> = choicesOf(id).filterNot(::isOff)

/** What the menu draws: a tool with nothing left inside is not worth a tile. */
fun RitalSettings.shownTools(place: ToolPlace): List<String> =
    toolsIn(place).filter { choicesOf(it).isEmpty() || visibleChoices(it).isNotEmpty() }

/** The full panel leaves out what is hidden here, by itself or with the tool that holds it. */
fun RitalSettings.isShown(id: String): Boolean =
    !isOff(id) && MenuItem.entries.none { id in it.choices && isOff(it.rawValue) }

fun RitalSettings.withPlace(id: String, place: ToolPlace): RitalSettings {
    if (place == ToolPlace.MENU && placeOf(id) != ToolPlace.MENU && toolsIn(ToolPlace.MENU).size >= MenuItem.LIMIT) return this
    val others = menuItems - id
    return withOff(id, place == ToolPlace.HIDDEN).copy(menuItems = if (place == ToolPlace.MENU) others + id else others)
}

/** One step up (-1) or down (1) among the tools of the same place. */
fun RitalSettings.withToolMoved(id: String, step: Int): RitalSettings {
    val group = toolsIn(placeOf(id))
    val other = group.getOrNull(group.indexOf(id) + step) ?: return this
    val order = toolIds().map { if (it == id) other else if (it == other) id else it }
    val services = order.flatMap { listOf(it) + choicesOf(it) }.mapNotNull(::serviceOf)
    return copy(toolOrder = order, serviceOrder = (services + serviceOrder).distinct())
}

/** The last choice of a tool stays; hide the tool itself instead. */
fun RitalSettings.withChoice(tool: String, choice: String, on: Boolean): RitalSettings =
    if (!on && visibleChoices(tool).all { it == choice }) this else withOff(choice, !on)

fun RitalSettings.withToolEdited(id: String, title: String, instruction: String): RitalSettings {
    val name = title.trim()
    val text = instruction.trim()
    if (customPrompt(id) != null) {
        if (name.isEmpty() || text.isEmpty()) return this
        return copy(customPrompts = customPrompts.map { if (it.id == id) it.copy(title = name, instruction = text) else it })
    }
    fun Map<String, String>.put(value: String) = if (value.isEmpty()) this - toolKey(id) else this + (toolKey(id) to value)
    return copy(
        customServiceTitles = customServiceTitles.put(name),
        customServicePrompts = if (hasInstruction(id)) customServicePrompts.put(text) else customServicePrompts,
    )
}

fun RitalSettings.withoutTool(id: String): RitalSettings = copy(
    customPrompts = customPrompts.filterNot { it.id == id },
    menuItems = menuItems - id,
    toolOrder = toolOrder - id,
    hiddenTools = hiddenTools - id,
)

/** Back to how the app came. The user's own tools stay, under "More". */
fun RitalSettings.withToolsReset(): RitalSettings = copy(
    menuItems = MenuItem.defaults,
    toolOrder = emptyList(),
    hiddenTools = emptySet(),
    serviceOrder = WritingAction.customizableServices,
    disabledServices = emptySet(),
    customServiceTitles = emptyMap(),
    customServicePrompts = emptyMap(),
)
