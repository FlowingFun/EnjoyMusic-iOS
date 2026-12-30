@preconcurrency import CarPlay
import UIKit
import Observation

@MainActor
final class CarScene: UIResponder, CPTemplateApplicationSceneDelegate {
    private weak var controller: CPInterfaceController?
    private var boot: Task<Void, Never>?

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didConnect interfaceController: CPInterfaceController) {
        controller = interfaceController
        let root = CPListTemplate(title: "轻柠音乐", sections: [])
        root.emptyViewTitleVariants = ["正在恢复音乐库"]
        interfaceController.setRootTemplate(root, animated: false, completion: nil)
        boot?.cancel()
        boot = Task { [weak self] in
            let session = MusicSession.shared
            await session.prepare()
            guard !Task.isCancelled, let self, self.controller === interfaceController else { return }
            self.showLibrary(root)
        }
    }

    private func showLibrary(_ root: CPListTemplate) {
        let session = MusicSession.shared
        let signedIn = withObservationTracking {
            session.account.isSignedIn
        } onChange: { [weak self, weak root] in
            Task { @MainActor in
                guard let self, let root, self.controller?.rootTemplate === root else { return }
                self.showLibrary(root)
            }
        }
        guard signedIn else {
            root.emptyViewTitleVariants = ["请在停车后使用手机登录"]
            root.updateSections([])
            return
        }
        let choices = [
            ("daily", "每日推荐", "sun.max"), ("radio", "私人漫游", "waveform"),
            ("favorites", "收藏歌曲", "heart"), ("recent", "最近播放", "clock")
        ]
        let items = choices.map { mode, title, icon in
            let row = CPListItem(text: title, detailText: nil, image: UIImage(systemName: icon))
            row.handler = { [weak self, weak root] _, done in
                defer { done() }
                session.start(mode) { [weak self, weak root] in
                    guard let controller = self?.controller, let root, controller.topTemplate === root else { return }
                    controller.pushTemplate(CPNowPlayingTemplate.shared, animated: true, completion: nil)
                }
            }
            return row
        }
        root.updateSections([CPListSection(items: items)])
    }

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didDisconnectInterfaceController interfaceController: CPInterfaceController) {
        boot?.cancel()
        boot = nil
        controller = nil
    }
}
