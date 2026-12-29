import UIKit

final class PickAProProsViewController: UITableViewController {

    // MARK: - State

    private let event: ClubEventRecord
    private var pros: [TournamentPro] = []
    private var isLoading = false

    // MARK: - Init

    init(event: ClubEventRecord) {
        self.event = event
        super.init(style: .insetGrouped)
    }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Pros"
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "cell")
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .add, target: self, action: #selector(addSingleTapped))
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        loadPros()
    }

    // MARK: - Load

    private func loadPros() {
        guard !isLoading else { return }
        isLoading = true
        Task {
            do {
                let rows = try await SupabaseService.shared.fetchTournamentPros(tournamentId: event.id)
                await MainActor.run {
                    self.pros = rows
                    self.isLoading = false
                    self.tableView.reloadData()
                }
            } catch {
                await MainActor.run { self.isLoading = false }
            }
        }
    }

    // MARK: - UITableViewDataSource

    override func numberOfSections(in tableView: UITableView) -> Int { 1 }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        pros.count + 1  // +1 for "Add from list…"
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        "Pro Roster (\(pros.count))"
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
        if indexPath.row == pros.count {
            var cfg = cell.defaultContentConfiguration()
            cfg.text = "Add from list…"
            cfg.textProperties.color = .systemBlue
            cell.contentConfiguration = cfg
            cell.selectionStyle = .default
            cell.accessoryType = .none
        } else {
            var cfg = cell.defaultContentConfiguration()
            cfg.text = pros[indexPath.row].name
            cell.contentConfiguration = cfg
            cell.selectionStyle = .none
            cell.accessoryType = .none
        }
        return cell
    }

    // MARK: - UITableViewDelegate

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if indexPath.row == pros.count { addFromListTapped() }
    }

    override func tableView(
        _ tableView: UITableView,
        trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath
    ) -> UISwipeActionsConfiguration? {
        guard indexPath.row < pros.count else { return nil }
        let delete = UIContextualAction(style: .destructive, title: "Delete") { [weak self] _, _, done in
            self?.confirmDelete(at: indexPath)
            done(true)
        }
        return UISwipeActionsConfiguration(actions: [delete])
    }

    // MARK: - Add Actions

    @objc private func addSingleTapped() {
        let ac = UIAlertController(title: "Add Pro", message: nil, preferredStyle: .alert)
        ac.addTextField { $0.placeholder = "Pro name" }
        ac.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        ac.addAction(UIAlertAction(title: "Add", style: .default) { [weak self, weak ac] _ in
            let name = (ac?.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { return }
            self?.performAdd(names: [name])
        })
        present(ac, animated: true)
    }

    private func addFromListTapped() {
        let ac = UIAlertController(title: "Add Pros", message: "One name per line.", preferredStyle: .alert)
        ac.addTextField { tf in
            tf.placeholder = "Scottie Scheffler\nRory McIlroy\n…"
        }
        ac.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        ac.addAction(UIAlertAction(title: "Add", style: .default) { [weak self, weak ac] _ in
            let raw = ac?.textFields?.first?.text ?? ""
            let names = raw.components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            guard !names.isEmpty else { return }
            self?.performAdd(names: names)
        })
        present(ac, animated: true)
    }

    // MARK: - Perform Add

    private func performAdd(names: [String]) {
        Task {
            do {
                var added: [TournamentPro] = []
                for name in names {
                    let pro = try await SupabaseService.shared.addTournamentPro(
                        tournamentId: event.id, name: name)
                    added.append(pro)
                }
                await MainActor.run {
                    self.pros.append(contentsOf: added)
                    self.pros.sort { $0.name < $1.name }
                    self.tableView.reloadData()
                }
            } catch {
                await MainActor.run { self.showAlert(error.localizedDescription) }
            }
        }
    }

    // MARK: - Delete

    private func confirmDelete(at indexPath: IndexPath) {
        guard indexPath.row < pros.count else { return }
        let pro = pros[indexPath.row]
        let ac = UIAlertController(
            title: "Remove \(pro.name)?",
            message: nil,
            preferredStyle: .alert
        )
        ac.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        ac.addAction(UIAlertAction(title: "Remove", style: .destructive) { [weak self] _ in
            self?.performDelete(pro: pro, at: indexPath)
        })
        present(ac, animated: true)
    }

    private func performDelete(pro: TournamentPro, at indexPath: IndexPath) {
        Task {
            do {
                try await SupabaseService.shared.deleteTournamentPro(proId: pro.id)
                await MainActor.run {
                    self.pros.removeAll { $0.id == pro.id }
                    self.tableView.reloadData()
                }
            } catch {
                await MainActor.run { self.showAlert(error.localizedDescription) }
            }
        }
    }

    // MARK: - Helpers

    private func showAlert(_ message: String) {
        let ac = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        ac.addAction(UIAlertAction(title: "OK", style: .default))
        present(ac, animated: true)
    }
}
