import UIKit

extension UIViewController {
    /// Validate hole count, optionally show the Play 9 / Play 18 dialog, then call `completion`.
    /// `completion` receives `true` if the user chose Play 18 (twice around), `false` for Play 9
    /// or for a normal 18-hole course. Presents an error and skips `completion` for incomplete courses.
    func presentCourseSetupIfNeeded(_ course: CourseProfile,
                                    then completion: @escaping (Bool) -> Void) {
        let count = course.pars.count
        guard count >= 9, count == 9 || count == 18 else {
            let detail = count < 9
                ? "Only \(count) hole\(count == 1 ? "" : "s") — needs at least 9."
                : "\(count) holes — must be exactly 9 or 18."
            let ac = UIAlertController(
                title: "Incomplete Course",
                message: "\(course.name) has incomplete data: \(detail) Edit the course in My Courses before starting a round.",
                preferredStyle: .alert)
            ac.addAction(UIAlertAction(title: "OK", style: .default))
            present(ac, animated: true)
            return
        }

        guard course.isNineHole else {
            completion(false)
            return
        }

        let ac = UIAlertController(
            title: "9-Hole Course",
            message: "\(course.name) is a 9-hole course.",
            preferredStyle: .alert)
        ac.addAction(UIAlertAction(title: "Play 9", style: .default) { _ in completion(false) })
        ac.addAction(UIAlertAction(title: "Play 18 (twice around)", style: .default) { _ in completion(true) })
        ac.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        present(ac, animated: true)
    }
}

extension UIViewController {
    /// Present a UIAlertController with `.actionSheet` style safely on iPad.
    /// On iPhone this is identical to `present(_:animated:)`.
    /// On iPad, if no `sourceView` is given, the sheet anchors to the center of the view.
    func presentActionSheet(_ ac: UIAlertController, from sourceView: UIView? = nil, sourceRect: CGRect? = nil) {
        if let pop = ac.popoverPresentationController {
            let sv = sourceView ?? view!
            pop.sourceView = sv
            if let rect = sourceRect {
                pop.sourceRect = rect
            } else if sourceView != nil {
                pop.sourceRect = sv.bounds
            } else {
                pop.sourceRect = CGRect(x: sv.bounds.midX, y: sv.bounds.midY, width: 0, height: 0)
                pop.permittedArrowDirections = []
            }
        }
        present(ac, animated: true)
    }

    func presentActionSheet(_ ac: UIAlertController, from barButton: UIBarButtonItem) {
        ac.popoverPresentationController?.barButtonItem = barButton
        present(ac, animated: true)
    }
}
