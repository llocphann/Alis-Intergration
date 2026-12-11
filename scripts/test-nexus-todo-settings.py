#!/usr/bin/env python3
"""Owned Nexus task/capture settings contract; host routing is tested in Alis."""
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
todo=(ROOT/'plugins/nexus/modules/settings/NexusTodoSettings.qml').read_text()
required = [
    'Translation.tr("To-do & Quick Notes")',
    'title: Translation.tr("Task source")',
    'Translation.tr("Note path pattern")',
    'Translation.tr("Heading")',
    'id: todoMarkdownNotePattern',
    'id: todoMarkdownHeading',
    'Config.setNestedValue("todo.nexus.dailyNote.folder", folder)',
    'Config.setNestedValue("todo.nexus.dailyNote.format", format)',
    'Config.setNestedValue("todo.nexus.dailyNote.plannerHeading", value)',
    'Config.setNestedValue("todo.nexus.dailyNote.plannerHeadingLevel", value)',
    'Config.setNestedValue("todo.nexus.dailyNote.defaultDurationMinutes", value)',
    'Config.setNestedValue("todo.nexus.sourceMode", "markdown-note")',
    'Translation.tr("Stored in Nexus")',
    'Todo.openNexusSource()',
]
for token in required:
    assert token in todo, f"Nexus task settings contract lost: {token}"
for retired in (
    'Todo.beginNexusSetup()',
    'Todo.cancelNexusSetup()',
    'Todo.reactivateInternal()',
    'Todo.previewInternalToNexus()',
    'Todo.migrateInternalToNexus(',
    'Todo.activateNexus()',
    'Translation.tr("Use Nexus source")',
    'Translation.tr("Use Alis")',
):
    assert retired not in todo, f"Retired Nexus link/setup control returned: {retired}"
assert 'Config.setNestedValue("todo.backend", "nexus")' not in todo
assert 'Translation.tr("Open source")' not in todo
for token in ['Day Planner', 'Planner heading', 'font.pixelSize: Appearance.font.pixelSize.smallest', 'id: zettelkastenVaultPath', 'Translation.tr("Vault path override")']:
    assert token not in todo, token
assert todo.count('Translation.tr("To-do & Quick Notes")')==1
assert todo.count('placeholderText: ""')>=3
assert '/^\\/+|\\/+$/g' in todo
assert 'notes.zettelkasten.folder' in todo and 'notes.zettelkasten.defaultType' in todo
for token in ['title: Translation.tr("Quick Notes")', 'Translation.tr("Default Zettelkasten type")', 'value: "Fleeting"', 'value: "Literature"', 'value: "Permanent"', 'Zettelkasten.folder']:
    assert token in todo, token
zettel=todo[todo.index('title: Translation.tr("Quick Notes")'):]
assert 'color: Appearance.colors.colSubtext' not in zettel
assert 'placeholderText: "00_Capture/03_Zettelkasten"' not in zettel
assert 'Translation.tr("Canonical task store")' not in todo
print('ALIS_INTERGRATION_NEXUS_TODO_SETTINGS_PASS')

INTEGRATIONS=todo
for removed_copy in (
    'Translation.tr("One Markdown file and heading.")',
    'Translation.tr("Nexus vault root.")',
    'Translation.tr("Fixed or date-based Markdown path.")',
    'Translation.tr("Checkboxes under this heading only.")',
    'Translation.tr("Direct Markdown sync.")',
    'Translation.tr("Capture to Zettelkasten; keep the draft.")',
    'Translation.tr("Blank = reuse Todo vault.")',
    'Translation.tr("Vault-relative capture folder.")',
    'Translation.tr("Uses the vault Zettelkasten template.")',
    'Translation.tr("Vault path override")',
):
    assert removed_copy not in INTEGRATIONS, f"redundant Settings copy returned: {removed_copy}"

for stale in (
    "Use one Markdown note source. The path may be fixed or contain date tokens",
    "Physical Nexus vault folder. Alis resolves the configured note strictly inside this directory.",
    "Physical Nexus vault folder. Alis resolves the configured note strictly inside this directory.",
    "Dashboard Quick Notes are drafts until capture. A successful capture creates one filesystem-canonical Zettelkasten note, then clears the unchanged draft.",
    "The generated Markdown follows the vault's Zettelkasten schema:",
):
    assert stale not in INTEGRATIONS, f"verbose/stale Settings copy returned: {stale}"
