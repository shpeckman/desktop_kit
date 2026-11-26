# src/desktop_kit/window/tab_arrange.cr
module DesktopKit
  class Tab
    # A layout of a tab's splits for `Tab#arrange`: one surface, or a row
    # or column of parts, each taking room in proportion to its weight.
    #
    # ```
    # # left takes a third, the column of top and bottom two thirds
    # column = Tab::Arrangement.new(vertical: [{top, 1.0}, {bottom, 1.0}])
    # tab.arrange(Tab::Arrangement.new(horizontal: [{left, 1.0}, {column, 2.0}]))
    # ```
    struct Arrangement
      getter surface : Surface?
      # Whether the parts sit side by side, else one above the other.
      getter? horizontal : Bool = false
      # The parts with their weights, from the left or top.
      getter parts : Array({Arrangement, Float64}) = [] of {Arrangement, Float64}

      def initialize(@surface : Surface)
      end

      # Lays *horizontal* out from the left to the right.
      def initialize(*, horizontal : Enumerable({Arrangement | Surface, Number}))
        @horizontal = true
        @parts = Arrangement.parts(horizontal)
      end

      # Lays *vertical* out from the top to the bottom.
      def initialize(*, vertical : Enumerable({Arrangement | Surface, Number}))
        @parts = Arrangement.parts(vertical)
      end

      protected def self.parts(list : Enumerable({Arrangement | Surface, Number})) : Array({Arrangement, Float64})
        parts = list.map do |(part, weight)|
          raise ArgumentError.new("arrangement weights must be positive, not #{weight}") unless weight > 0
          {part.is_a?(Surface) ? Arrangement.new(part) : part, weight.to_f64}
        end
        raise ArgumentError.new("an arrangement needs at least one part") if parts.empty?
        parts
      end

      # Returns the surfaces from the left or top.
      def surfaces : Array(Surface)
        list = [] of Surface
        collect(list)
        list
      end

      protected def collect(list : Array(Surface)) : Nil
        if surface = @surface
          list << surface
        else
          @parts.each(&.[0].collect(list))
        end
      end

      # The parts from *from* on as a split tree: the first part on the
      # left or top of the rest.
      protected def tree(from : Int32 = 0) : SplitTree(Surface)
        if surface = @surface
          return SplitTree(Surface).new(surface)
        end
        part, weight = @parts[from]
        first = part.tree
        return first if from == @parts.size - 1
        rest = sum_from(from + 1)
        direction = @horizontal ? Direction::Right : Direction::Down
        first.split(SplitTree::ROOT, direction, tree(from + 1), weight / (weight + rest))
      end

      private def sum_from(from : Int32) : Float64
        @parts[from..].sum { |(_, w)| w }
      end
    end

    # Lays the tab's splits out as *arrangement*, *zoom* filling the tab
    # when given, and keeps the active surface. Floats stay as they are.
    #
    # Raises `ArgumentError` unless *arrangement* holds each split of the
    # tab exactly once, `RuntimeError` once the tab is closed.
    def arrange(arrangement : Arrangement, zoom : Surface? = nil) : Nil
      raise RuntimeError.new("the tab is closed") if @destroyed
      tiles = [] of Surface
      @view.tree.each { |_, surface| tiles << surface }
      given = arrangement.surfaces
      unless given.size == tiles.size && given.to_set == tiles.to_set
        raise ArgumentError.new("the arrangement must hold each split of the tab once")
      end
      tree = arrangement.tree
      if zoom
        handle = tree.locate(zoom) || raise ArgumentError.new("the zoomed surface is not in the arrangement")
        tree = tree.zoom(handle)
      end
      @view.tree = tree
      @view.focus = @active
      sync_title
    end
  end
end
