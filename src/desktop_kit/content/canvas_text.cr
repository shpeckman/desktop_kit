# src/desktop_kit/content/canvas_text.cr
module DesktopKit
  # A unit of text an assistive tool asks a `Canvas` for.
  enum TextUnit
    Character
    Word
    Sentence
    Line
    Paragraph
  end

  # How urgently an assistive tool speaks an announcement.
  enum AnnouncePriority
    # Spoken when the tool is idle.
    Low
    # Spoken after what the tool is speaking.
    Medium
    # Spoken at once, interrupting the tool.
    High
  end

  abstract class Canvas < Content
    # Screen readers and other assistive tools read a canvas's text through
    # the `on_accessible_*` hooks; offsets count characters (code points)
    # from the start of the text. The canvas tells them of changes with
    # `#accessible_text_removed`, `#accessible_text_inserted`,
    # `#accessible_caret_moved` and `#accessible_selection_changed`.

    # :showdoc:
    #
    # Returns the text from offset *start* up to *stop*; *stop* may lie past
    # the end. The default has no text.
    protected def on_accessible_contents(start : Int32, stop : Int32) : String
      ""
    end

    # :showdoc:
    #
    # Returns the start and stop offsets of the *unit* of text at *offset*.
    protected def on_accessible_range(offset : Int32, unit : TextUnit) : {Int32, Int32}
      {offset, offset}
    end

    # :showdoc:
    #
    # Returns the offset of the text caret.
    protected def on_accessible_caret : Int32
      0
    end

    # :showdoc:
    #
    # Returns the selected parts of the text, each as start and stop offsets.
    protected def on_accessible_selection : Array({Int32, Int32})
      [] of {Int32, Int32}
    end

    # :showdoc:
    #
    # Returns the rectangle (x, y, width, height, in framebuffer pixels) that
    # holds the text from offset *start* up to *stop*, or `nil` when unknown.
    protected def on_accessible_extents(start : Int32, stop : Int32) : {Float64, Float64, Float64, Float64}?
    end

    # :showdoc:
    #
    # Returns the offset of the text at framebuffer pixel (*x*, *y*), or
    # `nil` when unknown.
    protected def on_accessible_offset(x : Float64, y : Float64) : Int32?
    end

    # Tells assistive tools that *text* at offset *start* is gone; the
    # hooks answer with the text that remains.
    def accessible_text_removed(start : Int32, text : String) : Nil
      return if @widget_destroyed || text.empty?
      @accessible_removed = {start, text}
      C.gtk_accessible_text_update_contents(@widget, C::GtkAccessibleTextContentChange::Remove, start, start + text.size)
    ensure
      @accessible_removed = nil
    end

    # Tells assistive tools that the text from offset *start* up to *stop*
    # is new; the hooks already answer with it.
    def accessible_text_inserted(start : Int32, stop : Int32) : Nil
      return if @widget_destroyed || stop <= start
      C.gtk_accessible_text_update_contents(@widget, C::GtkAccessibleTextContentChange::Insert, start, stop)
    end

    # Tells assistive tools that `#on_accessible_caret` changed.
    def accessible_caret_moved : Nil
      C.gtk_accessible_text_update_caret_position(@widget) unless @widget_destroyed
    end

    # Tells assistive tools that `#on_accessible_selection` changed.
    def accessible_selection_changed : Nil
      C.gtk_accessible_text_update_selection_bound(@widget) unless @widget_destroyed
    end

    # Has assistive tools speak *message* with *priority*.
    def announce(message : String, priority : AnnouncePriority = AnnouncePriority::Medium) : Nil
      return if @widget_destroyed
      C.gtk_accessible_announce(@widget, message, C::GtkAccessibleAnnouncementPriority.new(priority.value))
    end

    # The text `#accessible_text_removed` reports while GTK reads it back.
    @accessible_removed : {Int32, String}? = nil

    # Ties the widget to the canvas for the accessible text callbacks,
    # until `#destroy` unties it.
    private def bind_accessible : Nil
      C.g_object_set_data_full(@widget, CanvasText::KEY, Handles.retain(self.as(Canvas)), Handles::RELEASE)
    end

    private def unbind_accessible : Nil
      C.g_object_set_data_full(@widget, CanvasText::KEY, Pointer(Void).null, nil)
    end

    # GTK's calls of the accessible text hooks; GTK's offsets are unsigned,
    # its stop `G_MAXUINT` for the end of the text.
    protected def accessible_contents(start : UInt32, stop : UInt32) : String
      first = start.clamp(0_u32, Int32::MAX.to_u32).to_i32
      last = stop.clamp(start, Int32::MAX.to_u32).to_i32
      if removed = @accessible_removed
        at, text = removed
        return text[(first - at).clamp(0, text.size), (last - first).clamp(0, text.size)]? || ""
      end
      on_accessible_contents(first, last)
    end

    protected def accessible_range(offset : UInt32, unit : TextUnit) : {Int32, Int32}
      on_accessible_range(offset.clamp(0_u32, Int32::MAX.to_u32).to_i32, unit)
    end

    protected def accessible_caret : Int32
      on_accessible_caret
    end

    protected def accessible_selection : Array({Int32, Int32})
      on_accessible_selection
    end

    # The extents in logical pixels, which GTK takes.
    protected def accessible_extents(start : UInt32, stop : UInt32) : {Float64, Float64, Float64, Float64}?
      first = start.clamp(0_u32, Int32::MAX.to_u32).to_i32
      rect = on_accessible_extents(first, stop.clamp(start, Int32::MAX.to_u32).to_i32) || return
      scale = self.scale
      {rect[0] / scale, rect[1] / scale, rect[2] / scale, rect[3] / scale}
    end

    protected def accessible_offset(x : Float64, y : Float64) : Int32?
      scale = self.scale
      on_accessible_offset(x * scale, y * scale)
    end
  end

  # The GtkOverlay subclass a `Canvas` is, implementing GtkAccessibleText
  # with the canvas's `on_accessible_*` hooks.
  private module CanvasText
    KEY = "desktop-kit-canvas"

    @@type = 0_u64

    private def self.type : UInt64
      return @@type unless @@type == 0
      parent = C.gtk_overlay_get_type
      C.g_type_query(parent, out query)
      @@type = type = C.g_type_register_static_simple(parent, "DesktopKitCanvas", query.class_size, nil,
        query.instance_size, nil, C::GTypeFlags::Final)
      info = C::GInterfaceInfo.new(interface_init: INTERFACE_INIT)
      C.g_type_add_interface_static(type, C.gtk_accessible_text_get_type, pointerof(info))
      type
    end

    # A new canvas widget with accessible *role*.
    def self.widget(role : C::GtkAccessibleRole) : Widget
      widget = Widget.new(C.g_object_new_with_properties(type, 0, nil, nil))
      # `accessible-role` has no setter: GValue, GType by name (GIR has no
      # `get_type` for GtkAccessibleRole). Set before the AT context exists.
      value = C::GValue.new
      C.g_value_init(pointerof(value), C.g_type_from_name("GtkAccessibleRole"))
      C.g_value_set_enum(pointerof(value), role.value)
      C.g_object_set_property(widget, "accessible-role", pointerof(value))
      C.g_value_unset(pointerof(value))
      widget
    end

    # The canvas of *widget*, `nil` once it was destroyed.
    def self.canvas(widget : Void*) : Canvas?
      data = C.g_object_get_data(widget, KEY)
      Handles.get(data, Canvas) unless data.null?
    end

    # Runs a hook, logging what it raises: GTK calls these from C.
    def self.call(widget : Void*, default : T, & : Canvas -> T) : T forall T
      canvas = canvas(widget) || return default
      yield canvas
    rescue ex
      Log.error(exception: ex) { "canvas accessible text" }
      default
    end

    # A GBytes of *text*, which GTK takes.
    def self.bytes(text : String) : Void*
      C.g_bytes_new(text.to_unsafe.as(Void*), text.bytesize)
    end

    private INTERFACE_INIT = ->(iface : Void*, _data : Void*) do
      i = iface.as(C::GtkAccessibleTextInterface*)
      i.value.get_contents = GET_CONTENTS.pointer
      i.value.get_contents_at = GET_CONTENTS_AT.pointer
      i.value.get_caret_position = GET_CARET_POSITION.pointer
      i.value.get_selection = GET_SELECTION.pointer
      i.value.get_extents = GET_EXTENTS.pointer
      i.value.get_offset = GET_OFFSET.pointer
      nil
    end

    private GET_CONTENTS = ->(widget : Void*, start : UInt32, stop : UInt32) do
      CanvasText.bytes(CanvasText.call(widget, "", &.accessible_contents(start, stop)))
    end

    private GET_CONTENTS_AT = ->(widget : Void*, offset : UInt32, granularity : C::GtkAccessibleTextGranularity, start : UInt32*, stop : UInt32*) do
      unit = TextUnit.new(granularity.value)
      text = CanvasText.call(widget, {0, 0, ""}) do |canvas|
        first, last = canvas.accessible_range(offset, unit)
        {first, last, canvas.accessible_contents(first.to_u32, last.to_u32)}
      end
      start.value = text[0].to_u32
      stop.value = text[1].to_u32
      CanvasText.bytes(text[2])
    end

    private GET_CARET_POSITION = ->(widget : Void*) do
      CanvasText.call(widget, 0, &.accessible_caret).to_u32
    end

    private GET_SELECTION = ->(widget : Void*, count : LibC::SizeT*, ranges : C::GtkAccessibleTextRange**) do
      parts = CanvasText.call(widget, [] of {Int32, Int32}, &.accessible_selection)
      count.value = parts.size.to_u64
      return 0 if parts.empty?
      unless ranges.null?
        list = C.g_malloc_n(parts.size, sizeof(C::GtkAccessibleTextRange)).as(C::GtkAccessibleTextRange*)
        parts.each_with_index do |(first, last), i|
          list[i] = C::GtkAccessibleTextRange.new(start: first.to_u64, length: (last - first).to_u64)
        end
        ranges.value = list
      end
      1
    end

    # graphene_rect_t: x, y, width, height as floats.
    private GET_EXTENTS = ->(widget : Void*, start : UInt32, stop : UInt32, extents : Void*) do
      rect = CanvasText.call(widget, nil.as({Float64, Float64, Float64, Float64}?), &.accessible_extents(start, stop))
      return 0 unless rect
      floats = extents.as(Float32*)
      4.times { |i| floats[i] = rect[i].to_f32 }
      1
    end

    # graphene_point_t: x, y as floats.
    private GET_OFFSET = ->(widget : Void*, point : Void*, offset : UInt32*) do
      at = point.as(Float32*)
      found = CanvasText.call(widget, nil.as(Int32?), &.accessible_offset(at[0].to_f64, at[1].to_f64))
      return 0 unless found
      offset.value = found.to_u32
      1
    end
  end
end
