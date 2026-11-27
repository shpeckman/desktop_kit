# spec/gtk/content/canvas_text_spec.cr
require "../harness"

# Canvas whose accessible text is two lines.
class TextCanvas < DesktopKit::Canvas
  TEXT = "hello\nworld"

  property text = TEXT

  def initialize
    super(input_purpose: :terminal)
  end

  protected def on_render : Nil
  end

  protected def on_accessible_contents(start : Int32, stop : Int32) : String
    @text[start.clamp(0, @text.size), stop - start]? || ""
  end

  protected def on_accessible_range(offset : Int32, unit : DesktopKit::TextUnit) : {Int32, Int32}
    unit.line? ? (offset < 6 ? {0, 6} : {6, @text.size}) : {offset, offset + 1}
  end

  protected def on_accessible_caret : Int32
    8
  end

  protected def on_accessible_selection : Array({Int32, Int32})
    [{1, 3}, {6, 11}]
  end

  protected def on_accessible_extents(start : Int32, stop : Int32) : {Float64, Float64, Float64, Float64}?
    {start * 10.0, 0.0, (stop - start) * 10.0, 20.0}
  end

  protected def on_accessible_offset(x : Float64, y : Float64) : Int32?
    (x / 10).to_i32
  end
end

private alias C = DesktopKit::C

# The GtkAccessibleText vtable of *canvas*'s widget.
private def vtable(canvas : DesktopKit::Canvas) : C::GtkAccessibleTextInterface
  widget = canvas.widget.to_unsafe
  C.g_type_interface_peek(widget.as(Void**).value, C.gtk_accessible_text_get_type)
    .as(C::GtkAccessibleTextInterface*).value
end

private def string(bytes : Void*) : String
  data = C.g_bytes_get_data(bytes, out size)
  String.new(data.as(UInt8*), size).tap { C.g_bytes_unref(bytes) }
end

private def contents(canvas, start : UInt32, stop : UInt32) : String
  fn = Proc(Void*, UInt32, UInt32, Void*).new(vtable(canvas).get_contents, Pointer(Void).null)
  string(fn.call(canvas.widget.to_unsafe, start, stop))
end

describe DesktopKit::Canvas do
  before_all { GtkHarness.start }

  it "is accessible text with the terminal role" do
    run_steps(TestApp.new) do
      canvas = TextCanvas.new
      widget = canvas.widget.to_unsafe
      C.g_type_check_instance_is_a(widget, C.gtk_accessible_text_get_type).should eq 1
      C.gtk_accessible_get_accessible_role(widget).should eq C::GtkAccessibleRole::Terminal
    end
  end

  it "answers GTK with the accessible hooks" do
    run_steps(TestApp.new) do
      canvas = TextCanvas.new
      widget = canvas.widget.to_unsafe
      table = vtable(canvas)
      contents(canvas, 0_u32, UInt32::MAX).should eq TextCanvas::TEXT
      contents(canvas, 6_u32, 8_u32).should eq "wo"

      at = Proc(Void*, UInt32, C::GtkAccessibleTextGranularity, UInt32*, UInt32*, Void*).new(table.get_contents_at, Pointer(Void).null)
      start = stop = 0_u32
      string(at.call(widget, 7_u32, C::GtkAccessibleTextGranularity::Line, pointerof(start), pointerof(stop))).should eq "world"
      {start, stop}.should eq({6, 11})

      Proc(Void*, UInt32).new(table.get_caret_position, Pointer(Void).null).call(widget).should eq 8

      count = 0_u64
      ranges = Pointer(C::GtkAccessibleTextRange).null
      selection = Proc(Void*, LibC::SizeT*, C::GtkAccessibleTextRange**, Int32).new(table.get_selection, Pointer(Void).null)
      selection.call(widget, pointerof(count), pointerof(ranges)).should eq 1
      count.should eq 2
      {ranges[1].start, ranges[1].length}.should eq({6, 5})
      C.g_free(ranges.as(Void*))

      rect = StaticArray(Float32, 4).new(0)
      extents = Proc(Void*, UInt32, UInt32, Void*, Int32).new(table.get_extents, Pointer(Void).null)
      extents.call(widget, 2_u32, 4_u32, rect.to_unsafe.as(Void*)).should eq 1
      rect.to_a.should eq [20, 0, 20, 20]

      point = StaticArray[35.0_f32, 5.0_f32]
      offset = 0_u32
      Proc(Void*, Void*, UInt32*, Int32).new(table.get_offset, Pointer(Void).null)
        .call(widget, point.to_unsafe.as(Void*), pointerof(offset)).should eq 1
      offset.should eq 3
    end
  end

  it "tells assistive tools of changes and announcements" do
    run_steps(TestApp.new) do
      canvas = TextCanvas.new
      canvas.text = "world"
      canvas.accessible_text_removed(0, "hello\n")
      contents(canvas, 0_u32, UInt32::MAX).should eq "world"
      canvas.accessible_text_inserted(0, 5)
      canvas.accessible_caret_moved
      canvas.accessible_selection_changed
      canvas.announce("done", :high)
    end
  end
end
