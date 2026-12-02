# examples/dialogs.cr
#
# A notes window whose shortcuts ask the user things: rename the window
# in a prompt, clear the note after a destructive confirmation, send a
# desktop notification, show a toast and open a link.
#
#   crystal run examples/dialogs.cr
#
# Shift+Ctrl+R renames the window, Shift+Ctrl+L clears the note,
# Shift+Ctrl+T shows a toast, Shift+Ctrl+N sends a notification and
# Shift+Ctrl+O opens crystal-lang.org.
#
# Dropping files on the note inserts their paths; dropped text is inserted
# as is.
require "../src/desktop_kit"

lib LibGtk
  fun gtk_text_view_new : Void*
  fun gtk_text_view_get_buffer(view : Void*) : Void*
  fun gtk_text_view_set_left_margin(view : Void*, margin : Int32)
  fun gtk_text_view_set_top_margin(view : Void*, margin : Int32)
  fun gtk_text_buffer_set_text(buffer : Void*, text : UInt8*, length : Int32)
  fun gtk_text_buffer_insert_at_cursor(buffer : Void*, text : UInt8*, length : Int32)
  fun gtk_text_buffer_get_char_count(buffer : Void*) : Int32
end

module Dialogs
  DesktopKit.action Rename, "rename", scope: :window
  DesktopKit.action Clear, "clear", scope: :window
  DesktopKit.action Toast, "toast", scope: :window
  DesktopKit.action Notify, "notify", scope: :window

  # The shortcuts of the actions.
  BINDINGS = [
    DesktopKit::Binding.new("ctrl+shift+r", Rename.new),
    DesktopKit::Binding.new("ctrl+shift+l", Clear.new),
    DesktopKit::Binding.new("ctrl+shift+t", Toast.new),
    DesktopKit::Binding.new("ctrl+shift+n", Notify.new),
    DesktopKit::Binding.new("ctrl+shift+o", DesktopKit::Action::OpenUrl.new("https://crystal-lang.org")),
    DesktopKit::Binding.new("ctrl+q", DesktopKit::Action::Quit.new),
  ]

  # A text view that takes dropped files and text.
  class Note < DesktopKit::WidgetContent
    def initialize
      view = LibGtk.gtk_text_view_new
      LibGtk.gtk_text_view_set_left_margin(view, 12)
      LibGtk.gtk_text_view_set_top_margin(view, 8)
      super(DesktopKit::Widget.new(view))
    end

    def empty? : Bool
      LibGtk.gtk_text_buffer_get_char_count(buffer) == 0
    end

    def clear : Nil
      LibGtk.gtk_text_buffer_set_text(buffer, "", 0)
    end

    protected def on_drop(files : Array(Path)) : Bool
      insert(files.join('\n') + '\n')
    end

    protected def on_drop(text : String) : Bool
      insert(text)
    end

    private def insert(text : String) : Bool
      LibGtk.gtk_text_buffer_insert_at_cursor(buffer, text, text.bytesize)
      true
    end

    private def buffer : Void*
      LibGtk.gtk_text_view_get_buffer(widget)
    end
  end

  class App < DesktopKit::App
    protected def new_surface(context : DesktopKit::SurfaceContext) : DesktopKit::Content
      Note.new
    end

    protected def on_startup : Nil
      keymap.bindings = BINDINGS
    end

    protected def on_activate : Nil
      new_window
    end

    protected def perform(target : DesktopKit::Window, action : Rename) : Bool
      target.prompt("Rename Window", "An empty name restores the default.", text: target.title, confirm: "Rename") do |name|
        target.title_override = name.presence
      end
      true
    end

    protected def perform(target : DesktopKit::Window, action : Clear) : Bool
      note = target.tabs.first?.try(&.surfaces.first?).try(&.content).as?(Note) || return false
      if note.empty?
        target.toast("The note is already empty")
        return true
      end
      target.confirm("Clear the Note?", "Its text cannot be restored.", confirm: "Clear", destructive: true) do |clear|
        note.clear if clear
        target.toast(clear ? "Note cleared" : "Kept the note")
      end
      true
    end

    protected def perform(target : DesktopKit::Window, action : Toast) : Bool
      target.toast("Toasts stack and fade after three seconds")
      true
    end

    protected def perform(target : DesktopKit::Window, action : Notify) : Bool
      surface = target.tabs.first?.try(&.surfaces.first?) || return false
      surface.notify("Hello from desktop_kit", "Click to come back to this window.")
      true
    end
  end
end

exit Dialogs::App.new("org.example.Dialogs").run
