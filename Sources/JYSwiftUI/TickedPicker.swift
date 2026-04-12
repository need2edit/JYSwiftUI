//
//  TickedPicker.swift
//  JYSwiftUI
//
//  Created by Jake Young on 4/7/26.
//

// https://www.youtube.com/watch?v=14HGMJ0gSCk

import SwiftUI

// MARK: - Configuration

/// All the visual knobs for a TickedPicker, collected into one value type
/// so callers can customize the look without touching the picker itself.
struct TickConfig {
    /// How wide each individual tick mark rectangle is, in points.
    var tickWidth: CGFloat = 3

    /// The full height of a tick mark when it is "active" (selected or in the animation range).
    var tickHeight: CGFloat = 30

    /// Horizontal padding on each side of a tick mark.
    /// This controls the spacing between ticks — the total slot width for one tick
    /// is `tickWidth + (tickHPadding * 2)`.
    var tickHPadding: CGFloat = 3

    /// How tall an inactive tick is, expressed as a fraction (0–1) of `tickHeight`.
    /// For example, 0.55 means inactive ticks are 55% as tall as the active tick.
    var inActiveHeightProgress: CGFloat = 0.55

    /// The overall height of the picker's touch/interaction area.
    /// This is separate from `tickHeight` — it can be larger to give a comfortable tap target.
    var interactionHeight: CGFloat = 60

    /// Color of the currently selected tick mark.
    var activeTint: Color = .yellow

    /// Color of non-selected tick marks. Ticks outside the animation range
    /// are further dimmed to 40% opacity.
    var inactiveTint: Color = .primary

    /// Controls whether ticks "grow" from the top, bottom, or center.
    var alignment: Alignment = .bottom

    /// The spring animation used for tick height transitions and snap-to-position corrections.
    var animation: Animation = .interpolatingSpring(duration: 0.3, bounce: 0, initialVelocity: 0)

    /// Wrapper around SwiftUI.Alignment so we don't collide with the SwiftUI type name.
    /// Using our own enum keeps the public API clean (`.top`, `.bottom`, `.center`)
    /// while still mapping to the real SwiftUI values internally.
    enum Alignment: String, CaseIterable {
        case top, bottom, center

        var value: SwiftUI.Alignment {
            switch self {
            case .top: return .top
            case .bottom: return .bottom
            case .center: return .center
            }
        }
    }
}

// MARK: - TickedPicker

/// A horizontal, ruler-style numeric picker.
///
/// Think of a physical ruler — the user scrolls left and right through tick marks
/// numbered 0 through `count`, and the currently centered tick is the selected value.
///
/// ## How it works at a high level
///
/// 1. A horizontal `ScrollView` contains one small `Rectangle` per tick (0...count).
/// 2. Horizontal safe-area padding pushes the first and last ticks to the center,
///    so every value is reachable.
/// 3. As the user scrolls, `onScrollGeometryChange` converts the pixel offset
///    into a tick index and updates `scrollIndex`.
/// 4. `.scrollTargetBehavior(.viewAligned)` makes the scroll view snap to individual
///    ticks so we always land cleanly on an integer value.
/// 5. `selection` is a two-way `@Binding`:
///    - Scrolling updates `selection` (internal → external).
///    - Setting `selection` from outside scrolls to that tick (external → internal).
///
/// ## The animation range trick
///
/// When scrolling from tick 3 to tick 7, ticks 3–7 all briefly appear at full height
/// before collapsing back down. This creates a smooth "wave" effect as the picker
/// moves. That range is tracked by `animationRange`.
public struct TickedPicker: View {
    /// The maximum selectable value. The picker shows ticks for 0...count.
    var count: Int

    /// Visual configuration. Uses sensible defaults if not provided.
    var config: TickConfig = .init()

    /// Two-way binding to the currently selected integer value.
    /// Changes here scroll the picker; scrolling the picker writes back here.
    @Binding var selection: Int

    // MARK: Private State

    /// The tick index derived from the current scroll offset.
    /// This is the "source of truth" for what tick is centered during a scroll gesture.
    @State private var scrollIndex: Int = 0

    /// Drives the ScrollView's position. Setting this programmatically scrolls the view.
    /// It's an Optional because ScrollView's scrollPosition API requires it.
    @State private var scrollPosition: Int?

    /// Tracks whether the user is actively scrolling, decelerating, or idle.
    /// We ignore scroll offset updates while idle to avoid feedback loops.
    @State private var scrollPhase: ScrollPhase = .idle

    /// The range of tick indices that should appear at full height right now.
    /// During a scroll from index 3→7, this would be 3...7, making all those
    /// ticks "pop up" to full height. When scrolling stops, it collapses to
    /// just the selected index (e.g. 7...7).
    @State private var animationRange: ClosedRange<Int> = 0...0

    /// Guards against premature interaction. We need a brief delay on first
    /// appear to let the scroll view settle to the initial position without
    /// the user accidentally touching it mid-setup.
    @State private var isIntialSetupDone: Bool = false


    public var body: some View {
        // GeometryReader gives us the available width so we can center the first/last tick.
        GeometryReader {
            let size = $0.size
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    // One tick mark per integer value, 0 through count (inclusive).
                    ForEach(0...count, id: \.self) { index in
                        TickView(for: index)
                    }
                }
                .frame(height: config.tickHeight)
                .frame(maxHeight: .infinity)
                // Make the entire row tappable, not just the visible rectangles.
                .contentShape(.rect)
                // Tell the scroll view that each child is a snap target.
                .scrollTargetLayout()
            }
            .scrollIndicators(.hidden)
            // Snap to exactly one tick at a time — prevents flinging past multiple values.
            .scrollTargetBehavior(.viewAligned(limitBehavior: .alwaysByOne))
            // Bind the scroll position so we can read AND write it programmatically.
            .scrollPosition(id: $scrollPosition, anchor: .center)
            // Add horizontal insets so that tick 0 and tick `count` can be centered.
            // Without this, the first tick would be stuck at the leading edge.
            .safeAreaPadding(.horizontal, (size.width - width) / 2)

            // MARK: Scroll offset → index conversion
            // This fires continuously as the scroll offset changes.
            .onScrollGeometryChange(for: CGFloat.self) {
                // Calculate the "real" offset by adding content insets to the raw offset.
                $0.contentOffset.x + $0.contentInsets.leading
            } action: { oldValue, newValue in
                // Ignore updates when idle — they come from programmatic position
                // changes and would create feedback loops.
                guard scrollPhase != .idle else { return }

                // Convert pixel offset to nearest tick index, clamped to valid range.
                let index = max(min(Int((newValue / width).rounded()), count), 0)
                let previousScrollIndex = scrollIndex
                scrollIndex = index

                // Build the animation range spanning from the old index to the new one.
                // This makes all ticks between old and new positions appear at full height,
                // creating a smooth "wave" as the user scrolls.
                let isGreater = scrollIndex > previousScrollIndex
                let leadingBound = isGreater ? previousScrollIndex : scrollIndex
                let trailingBound = !isGreater ? previousScrollIndex : scrollIndex

                animationRange = leadingBound...trailingBound

            }

            // MARK: Scroll phase changes (started, decelerating, idle)
            .onScrollPhaseChange { oldPhase, newPhase in
                scrollPhase = newPhase
                // Collapse the animation range to just the current tick —
                // the "wave" effect is only active while scrolling.
                animationRange = scrollIndex...scrollIndex

                // Snap correction: `.viewAligned` sometimes leaves the scroll
                // position slightly off-center. When scrolling finishes (idle),
                // if the position doesn't match our calculated index, nudge it
                // into place with an animation.
                if newPhase == .idle && scrollPosition != scrollIndex {
                    withAnimation(config.animation) {
                        scrollPosition = scrollIndex
                    }
                }
            }

        }
        .frame(height: config.interactionHeight)

        // MARK: Initial setup
        // On first appear, jump to the initial selection without animation,
        // then enable interaction after a short delay. The delay prevents
        // the user from accidentally scrolling before the view has settled.
        .task {
            guard !isIntialSetupDone else { return }
            updateScrollPosition(selection: selection)
            try? await Task.sleep(for: .seconds(0.05))
            isIntialSetupDone = true


        }
        // Block touches until initial setup is done.
        .allowsHitTesting(isIntialSetupDone)

        // MARK: Two-way binding sync

        // Internal → External: When the user scrolls to a new tick, push
        // the new value out through the binding.
        .onChange(of: scrollIndex) { oldValue, newValue in
            // Wrapped in Task to avoid modifying state during a view update cycle.
            Task { selection = newValue }
        }
        // External → Internal: When the parent sets `selection` programmatically
        // (e.g. a "Reset" button), scroll the picker to match.
        .onChange(of: selection) { oldValue, newValue in
            // Skip if we're already there — avoids an infinite loop where
            // scrolling sets selection, which triggers this, which scrolls again.
            guard scrollIndex != newValue else { return }

            updateScrollPosition(selection: newValue)
        }
        // Hide any tick marks that overflow the picker's bounds.
        .clipped()
    }

    // MARK: - Tick Mark View

    /// Renders a single tick mark rectangle.
    ///
    /// The tick's appearance depends on its relationship to the current selection:
    /// - **Selected tick** (`scrollIndex == index`): uses `activeTint` color (yellow by default).
    /// - **In animation range**: full `inactiveTint` opacity and full height — these are
    ///   the ticks "swept over" during a scroll gesture.
    /// - **Outside animation range**: 40% opacity and shorter height (`inActiveHeightProgress`).
    @ViewBuilder
    func TickView(for index: Int) -> some View {
        let height = config.tickHeight
        let isInside = animationRange.contains(index)
        let fillColor = scrollIndex == index ? config.activeTint : config.inactiveTint.opacity(isInside ? 1 : 0.4)
        Rectangle()
            .fill(fillColor)
            .frame(
                width: config.tickWidth,
                // Full height if inside the animation range, otherwise shrunk.
                height: height * (isInside ? 1 : config.inActiveHeightProgress))
            // Place the tick inside its full-size slot, aligned per config.
            // This is what makes ticks grow from the bottom, top, or center.
            .frame(width: width, height: height, alignment: config.alignment.value)
            // Animate only the *exit* from the animation range (when isInside flips to false).
            // Entry is instant (.none) so the wave "pops up" immediately as you scroll.
            .animation(isInside ? .none : config.animation, value: isInside)
    }

    // MARK: - Helpers

    /// Sets the scroll position, scroll index, and animation range all at once.
    /// Used for initial setup and when the parent drives `selection` programmatically.
    /// Clamps the value to 0...count to avoid out-of-bounds issues.
    func updateScrollPosition(selection: Int) {
        let safeSelection = max(min(selection, count), 0)
        scrollPosition = safeSelection
        scrollIndex = safeSelection
        animationRange = safeSelection...safeSelection
    }

    /// The total horizontal space one tick occupies: the tick rectangle itself
    /// plus padding on both sides. Used to convert between pixel offsets and tick indices.
    var width: CGFloat {
        config.tickWidth + (config.tickHPadding * 2)
    }
}

// MARK: - Preview / Playground

/// A demo view showing the TickedPicker used as a centimeter measurement selector.
/// Use Xcode Previews to see this in action.
struct TickPlayground: View {
    var config: TickConfig {
        .init(tickWidth: 2, alignment: .center)
    }
    @State var selection: Int = 5

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Text("\(selection)")
                        .font(.system(size: 36))
                        .monospaced()
                        .fontWeight(.medium)
                    Text("cm")
                        .monospaced()
                        .fontWeight(.medium)
                }
                TickedPicker(count: 250, config: config, selection: $selection)
                // Demonstrates programmatic selection — tapping this button
                // drives `selection`, which the picker reacts to via onChange.
                Button("Update to 20") {
                    selection = 20
                }
            }.navigationTitle("Tick Picker")
        }
    }
}

#Preview {
    TickPlayground()
}
