//
//  SceneDelegate.swift
//  Wolfmore-5Man
//
//  Created by Tom BUTLER on 9/24/25.
//

import UIKit

class SceneDelegate: UIResponder, UIWindowSceneDelegate {

    var window: UIWindow?

    // ONE copy only
    func scene(_ scene: UIScene,
               willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions) {

        // Boot your persisted game (or create a fresh one)
        if !GameManager.shared.loadLastOpened() {
            GameManager.shared.startNewGame()
        }

        // If you're using storyboards, keep this guard and you're done
        guard let windowScene = (scene as? UIWindowScene) else { return }

        window?.maximumContentSizeCategory = .accessibilityMedium

        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            ReviewPrompter.maybeRequest(in: windowScene)
        }

        // Handle deep links / file opens on cold launch
        if let url = connectionOptions.urlContexts.first?.url {
            DispatchQueue.main.async { [weak self] in
                if url.isFileURL && url.pathExtension.lowercased() == "wolfmore" {
                    self?.handleWolfmoreFile(url)
                } else {
                    self?.handleURL(url)
                }
            }
        }
    }

    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        guard let url = URLContexts.first?.url else { return }
        if url.isFileURL && url.pathExtension.lowercased() == "wolfmore" {
            handleWolfmoreFile(url)
        } else {
            handleURL(url)
        }
    }

    // MARK: - Pass Game import

    private func handleWolfmoreFile(_ url: URL) {
        // Files from iMessage/Files app arrive as security-scoped URLs.
        // Must bracket the read with start/stop or Data(contentsOf:) silently returns nil.
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }

        guard let data = try? Data(contentsOf: url),
              var game = try? JSONDecoder().decode(GameData.self, from: data) else {
            showFileError()
            return
        }

        GameManager.shared.currentGame = game
        GameManager.shared.normalizeCurrentIfNeeded()
        GameManager.shared.saveCurrent()

        let hole = (game.hole) + 1
        let activePlayers = zip(game.playerNames, game.playerActivated)
            .filter { !$0.0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.1 }
            .count

        guard let root = window?.rootViewController else { return }

        let sb = UIStoryboard(name: "Main", bundle: nil)
        guard let roundNav = sb.instantiateViewController(withIdentifier: "RoundNav") as? UINavigationController else { return }

        let presentGame = {
            root.present(roundNav, animated: true) {
                let ac = UIAlertController(
                    title: "Game Received",
                    message: "Continuing from hole \(hole) with \(activePlayers) player\(activePlayers == 1 ? "" : "s").",
                    preferredStyle: .alert
                )
                ac.addAction(UIAlertAction(title: "Let's Play", style: .default))
                roundNav.present(ac, animated: true)
            }
        }

        if root.presentedViewController != nil {
            root.dismiss(animated: false, completion: presentGame)
        } else {
            presentGame()
        }
    }

    private func showFileError() {
        guard let root = window?.rootViewController else { return }
        let ac = UIAlertController(title: "Couldn't Open Game",
                                   message: "The .wolfmore file could not be read. Make sure it was exported from WolfMore.",
                                   preferredStyle: .alert)
        ac.addAction(UIAlertAction(title: "OK", style: .default))
        root.present(ac, animated: true)
    }

    // MARK: - URL routing

    private func handleURL(_ url: URL) {
        guard url.scheme?.lowercased() == "wolfmore",
              let host = url.host?.lowercased(),
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let code = components.queryItems?.first(where: { $0.name == "code" })?.value
        else { return }

        guard let root = window?.rootViewController else { return }
        let nav = (root as? UINavigationController) ?? root.navigationController

        if host == "game" {
            Task {
                do {
                    let game = try await SupabaseService.shared.fetchSharedGame(code: code)
                    GameManager.shared.currentGame = game
                    GameManager.shared.normalizeCurrentIfNeeded()
                    GameManager.shared.saveCurrent()

                    let hole = game.hole + 1
                    let activePlayers = zip(game.playerNames, game.playerActivated)
                        .filter { !$0.0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.1 }
                        .count

                    await MainActor.run {
                        let sb = UIStoryboard(name: "Main", bundle: nil)
                        guard let roundNav = sb.instantiateViewController(withIdentifier: "RoundNav") as? UINavigationController else { return }

                        let presentGame = {
                            root.present(roundNav, animated: true) {
                                let ac = UIAlertController(
                                    title: "Game Received",
                                    message: "Continuing from hole \(hole) with \(activePlayers) player\(activePlayers == 1 ? "" : "s").",
                                    preferredStyle: .alert
                                )
                                ac.addAction(UIAlertAction(title: "Let's Play", style: .default))
                                roundNav.present(ac, animated: true)
                            }
                        }

                        if root.presentedViewController != nil {
                            root.dismiss(animated: false, completion: presentGame)
                        } else {
                            presentGame()
                        }
                    }
                } catch {
                    await MainActor.run {
                        let ac = UIAlertController(title: "Couldn't Open Game",
                                                   message: "The shared game could not be loaded. Make sure you have an internet connection.",
                                                   preferredStyle: .alert)
                        ac.addAction(UIAlertAction(title: "OK", style: .default))
                        root.present(ac, animated: true)
                    }
                }
            }

        } else if host == "watch" {
            let vc = WolfSpectatorViewController()
            vc.sessionCode = code
            nav?.pushViewController(vc, animated: true)

        } else if host == "join" {
            let vc = ClubEventJoinViewController(prefillCode: code)
            let nav2 = UINavigationController(rootViewController: vc)
            nav2.modalPresentationStyle = .formSheet
            root.present(nav2, animated: true)

        } else if host == "event" {
            WolfActions.joinEventFromDeepLink(code: code, from: root)

        } else if host == "match" || host == "nassau" {
            // "match" is the current scheme; "nassau" kept for older invite links
            guard GameManager.shared.currentGame != nil else {
                let alert = UIAlertController(
                    title: "No Round in Progress",
                    message: "Start your round first, then join the match.",
                    preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "OK", style: .default))
                root.present(alert, animated: true)
                return
            }
            WolfActions.routeJoin(code: code, from: root)
        }
    }

    func sceneWillResignActive(_ scene: UIScene) {
        GameManager.shared.saveCurrent()
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        GameManager.shared.saveCurrent()
    }

    // (Other lifecycle methods optional)
}
