import AppKit
import GlanslateCore
import SwiftUI

/// Shows help above other overlay windows without activating the app or taking focus.
@MainActor
final class ToolbarTooltip {
    private var panel: OverlayPanel?
    private weak var anchor: TooltipTrackingView?
    private var showTask: Task<Void, Never>?

    fileprivate func schedule(for view: TooltipTrackingView) {
        hide()
        anchor = view
        showTask = Task { [weak self, weak view] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled, let view else { return }
            self?.show(near: view)
        }
    }

    fileprivate func refresh(for view: TooltipTrackingView) {
        if anchor === view && panel?.isVisible == true { show(near: view) }
    }

    fileprivate func hide(for view: TooltipTrackingView) {
        if anchor === view { hide() }
    }

    func hide() {
        anchor = nil
        showTask?.cancel()
        showTask = nil
        panel?.orderOut(nil)
    }

    private func show(near view: TooltipTrackingView) {
        guard let window = view.window, window.isVisible, let screen = window.screen,
              view.bounds.contains(view.convert(window.mouseLocationOutsideOfEventStream, from: nil)) else { return }
        let buttonFrame = window.convertToScreen(view.convert(view.bounds, to: nil))
        let anchorFrame = CGRect(x: buttonFrame.minX, y: window.frame.minY, width: buttonFrame.width, height: window.frame.height)
        let label = NSHostingView(rootView: Text(view.title)
            .font(.callout)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(.regularMaterial, in: .rect(cornerRadius: 6))
            .accessibilityHidden(true)
            .fixedSize())
        label.sizingOptions = [.intrinsicContentSize]
        let placement = FloatingToolbarPlacement.place(toolbar: label.fittingSize, near: anchorFrame, within: screen.visibleFrame, gap: 3)
        let panel = panel ?? OverlayPanel(frame: placement.frame)
        panel.ignoresMouseEvents = true
        panel.level = NSWindow.Level(rawValue: window.level.rawValue + 1)
        panel.contentView = label
        panel.setFrame(placement.frame, display: true)
        panel.orderFrontRegardless()
        self.panel = panel
    }
}

private final class TooltipTrackingView: NSView {
    weak var tooltip: ToolbarTooltip?
    var title = "" {
        didSet { if title != oldValue { tooltip?.refresh(for: self) } }
    }
    private var tracking: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        // The nonactivating toolbar can be used while another app is active.
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil { tooltip?.hide(for: self) }
        super.viewWillMove(toWindow: newWindow)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func mouseEntered(with event: NSEvent) { tooltip?.schedule(for: self) }
    override func mouseExited(with event: NSEvent) { tooltip?.hide(for: self) }
}

private struct TooltipTrackingArea: NSViewRepresentable {
    let title: String
    let tooltip: ToolbarTooltip

    func makeNSView(context: Context) -> TooltipTrackingView { TooltipTrackingView() }

    func updateNSView(_ view: TooltipTrackingView, context: Context) {
        view.tooltip = tooltip
        view.title = title
    }
}

extension View {
    func toolbarTooltip(_ title: String, using tooltip: ToolbarTooltip) -> some View {
        background { TooltipTrackingArea(title: title, tooltip: tooltip) }
            .accessibilityHint(Text(title))
    }
}
