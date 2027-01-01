import AppKit
import SwiftUI
import Testing

@testable import Pavonis

/// A page that stays at its end, in a window that is not shown.
@MainActor struct PageScrollTests {
    /// What is under the page gets its height from the window, so a new size of the window gives the page two heights in one
    /// layout, as the title bar does in the app.
    private struct Page: View {
        @State private var under: CGFloat = 0

        var body: some View {
            VStack(spacing: 0) {
                PageColumn(top: 0, takesKeys: false, followsEnd: true, back: {}) {
                    Color.clear.frame(height: 2000)
                }
                Color.clear.frame(height: under)
            }
            .onGeometryChange(for: CGFloat.self) {
                $0.size.height / 10
            } action: {
                under = $0
            }
        }
    }

    /// In a process of its own, which ends by itself: a layout that never ends would hang the other tests.
    @Test func aWindowThatJumpsToAnotherSizeKeepsThePageAtItsEnd() async {
        await #expect(processExitsWith: .success) { @MainActor in
            Thread.detachNewThread {
                Thread.sleep(forTimeInterval: 20)
                exit(EXIT_FAILURE)
            }
            let window = NSWindow(
                contentRect: CGRect(x: 0, y: 0, width: 760, height: 440), styleMask: .borderless, backing: .buffered,
                defer: false)
            let content = NSHostingView(rootView: Page())
            window.contentView = content
            @MainActor func scroll(in view: NSView) -> NSScrollView? {
                if let view = view as? NSScrollView { return view }
                return view.subviews.lazy.compactMap { scroll(in: $0) }.first
            }
            for height in [440.0, 760, 440, 1000] {
                window.setContentSize(CGSize(width: 760, height: height))
                var isAtEnd = false
                while !isAtEnd {
                    window.layoutIfNeeded()
                    try await Task.sleep(for: .milliseconds(20))
                    let page = try #require(scroll(in: content))
                    isAtEnd =
                        abs(page.frame.height - height * 0.9) < 1
                        && abs(page.documentVisibleRect.maxY - (page.documentView?.frame.height ?? 0)) < 2
                }
            }
        }
    }
}
