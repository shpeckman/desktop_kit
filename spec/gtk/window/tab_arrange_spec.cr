# spec/gtk/window/tab_arrange_spec.cr
require "../harness"

private alias Arrangement = DesktopKit::Tab::Arrangement

describe DesktopKit::Tab do
  before_all { GtkHarness.start }

  it "lays its splits out as an arrangement" do
    app = TestApp.new
    run_steps(app) do
      window = app.new_window
      tab = window.tabs.first
      a = tab.surfaces.first
      b = a.split(:right)
      c = b.split(:right)
      settle
      column = Arrangement.new(vertical: [{b, 1}, {c, 3}])
      tab.arrange(Arrangement.new(horizontal: [{column, 2}, {a, 1}]))
      tree = tab.@view.tree
      tab.surfaces.should eq [b, c, a]
      root = tree[DesktopKit::SplitTree::ROOT].as(DesktopKit::SplitTree::Split)
      root.layout.horizontal?.should be_true
      root.ratio.should be_close(2.0 / 3.0, 1e-9)
      inner = tree[root.left].as(DesktopKit::SplitTree::Split)
      inner.layout.vertical?.should be_true
      inner.ratio.should be_close(0.25, 1e-9)
      tab.active_surface.should eq c
      tab.zoomed?.should be_false

      tab.arrange(Arrangement.new(horizontal: [{a, 1}, {b, 1}, {c, 1}]), zoom: a)
      tab.zoomed?.should be_true
      tab.surfaces.should eq [a, b, c]
      root = tab.@view.tree[DesktopKit::SplitTree::ROOT].as(DesktopKit::SplitTree::Split)
      root.ratio.should be_close(1.0 / 3.0, 1e-9)
    end
  end

  it "takes only an arrangement of each of its splits" do
    app = TestApp.new
    run_steps(app) do
      window = app.new_window
      tab = window.tabs.first
      a = tab.surfaces.first
      b = a.split(:down)
      expect_raises(ArgumentError) { tab.arrange(Arrangement.new(a)) }
      expect_raises(ArgumentError) { tab.arrange(Arrangement.new(horizontal: [{a, 1}, {a, 1}])) }
      expect_raises(ArgumentError) { Arrangement.new(horizontal: [{a, 0}, {b, 1}]) }
      expect_raises(ArgumentError) { tab.arrange(Arrangement.new(vertical: [{a, 1}, {b, 1}]), zoom: window.new_tab.surfaces.first) }
    end
  end
end
