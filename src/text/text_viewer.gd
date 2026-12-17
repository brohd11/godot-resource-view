#! namespace ResourceView class TextViewer
extends CodeEdit

const TextSyntaxHighlighter = preload("uid://bkcb5j8x3qydh") #! resolve SyntaxHighlighters.Components.TextSyntaxHighlighter

# GDScriptSyntaxHighlighter is editor-only: named directly, this script wouldn't compile in an
# export template. Outside the editor .gd falls back to the generic highlighter.
const GDSCRIPT_HIGHLIGHTER = &"GDScriptSyntaxHighlighter"

func set_path(path:String):
	if path.get_extension() == "gd" and ClassDB.class_exists(GDSCRIPT_HIGHLIGHTER):
		if syntax_highlighter == null or syntax_highlighter.get_class() != GDSCRIPT_HIGHLIGHTER:
			syntax_highlighter = ClassDB.instantiate(GDSCRIPT_HIGHLIGHTER)
	else:
		if not syntax_highlighter is TextSyntaxHighlighter:
			syntax_highlighter = TextSyntaxHighlighter.new()
			syntax_highlighter.palette.apply_editor_settings()
		syntax_highlighter.extension = path.get_extension()
	
	text = FileAccess.get_file_as_string(path)
