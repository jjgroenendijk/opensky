// A spinner, a line of text, and a bar at the top of the screen while the game loads.

import OpenSkyPlay
import UIKit

final class LoadingNoticeView: UIView {
    private static let barWidth: CGFloat = 220

    private let spinner = UIActivityIndicatorView(style: .medium)
    private let label = UILabel()
    private let bar = UIProgressView(progressViewStyle: .default)

    var notice: LoadingNotice? {
        didSet {
            guard notice != oldValue else { return }
            show()
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = UIColor(white: 0, alpha: 0.55)
        layer.cornerRadius = 14
        spinner.color = .white
        spinner.startAnimating()
        label.font = .monospacedDigitSystemFont(ofSize: 15, weight: .medium)
        label.textColor = .white
        let line = UIStackView(arrangedSubviews: [spinner, label])
        line.spacing = 10
        let stack = UIStackView(arrangedSubviews: [line, bar])
        stack.axis = .vertical
        stack.spacing = 10
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            bar.widthAnchor.constraint(equalToConstant: Self.barWidth),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -18)
        ])
        show()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        nil
    }

    private func show() {
        isHidden = notice == nil
        guard let notice else { return }
        let percent = notice.progress
            .map { " \($0.formatted(.percent.precision(.fractionLength(0))))" }
        label.text = notice.text + (percent ?? "")
        bar.isHidden = notice.progress == nil
        bar.progress = Float(notice.progress ?? 0)
    }
}
