//
//
//  //
//  //
//  CoursePickerViewController.swift
//  WolfmoreGolf
//
//  Created by Tom BUTLER on 2/19/26.
//


import UIKit

final class CoursePickerViewController: UITableViewController, UISearchResultsUpdating {

    // MARK: - Types

    private enum SortMode {
        case groupedLocation
        case nameAZ
        case groupedArchitect
    }

    private enum CourseFilter: Equatable {
        case all
        case resort
        case privateClub
        case publicCourse
        case rtj
        case resortBrand
        case trump
        case omni
        case custom
    }
    private enum LocationGrouping {
        case state
        case region
    }

    // MARK: - Callbacks

    var onPickCourse: ((UUID) -> Void)?
    var onTapAddCourse: (() -> Void)?

    /// Set to true when the picker is used in a context where creating a custom
    /// course isn't supported (e.g. Club Event form). Hides the "Create Custom
    /// Course" option from the + menu; "Search Online Courses…" still works.
    var hidesCreateCustomCourse: Bool = false

    // MARK: - Data

    private var all: [CourseProfile] = []
    private var filtered: [CourseProfile] = []
    private var sections: [(title: String, items: [CourseProfile])] = []

    // MARK: - UI State

    private var sortMode: SortMode = .groupedLocation
    private var activeFilter: CourseFilter = .all
    private var locationGrouping: LocationGrouping = .state
    private var collapsedSections: Set<Int> = []

    private let searchController = UISearchController(searchResultsController: nil)

    private var searchText: String {
        (searchController.searchBar.text ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var homeCourseUUID: UUID? {
        let raw = ProfileStore.homeCourseID.trimmingCharacters(in: .whitespacesAndNewlines)
        return UUID(uuidString: raw)
    }

    private let summaryHeader = UIView()
    private let summaryLabel1 = UILabel()
    private let summaryLabel2 = UILabel()
    private let hintLabel     = UILabel()

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()

        title = "Choose Course"
        tableView = UITableView(frame: .zero, style: .insetGrouped)

        navigationItem.leftBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .cancel,
            target: self,
            action: #selector(cancelTapped)
        )

        navigationItem.rightBarButtonItems = [
            UIBarButtonItem(barButtonSystemItem: .add, target: self, action: #selector(addTapped)),
            UIBarButtonItem(title: "Filter", style: .plain, target: self, action: #selector(filterTapped))
        ]

        configureSummaryHeader()
        configureSearch()
        reloadCourses()
    }

    // MARK: - Setup
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        showHomeCourseHintIfNeeded()
    }
    private func showHomeCourseHintIfNeeded() {
        let key = "onboarding_home_course"
        let defaults = UserDefaults.standard

        if defaults.bool(forKey: key) { return }

        let ac = UIAlertController(
            title: "⭐ Set Your Home Course",
            message: """
    Your Home Course helps WolfMore:

    • Track your stats by course  
    • Improve remote Nassau matchups  
    • Personalize your experience  

    You can set it when selecting a course.
    """,
            preferredStyle: .alert
        )

        ac.addAction(UIAlertAction(title: "Got It", style: .default))
        ac.addAction(UIAlertAction(title: "Don't Show Again", style: .destructive) { _ in
            defaults.set(true, forKey: key)
        })

        present(ac, animated: true)
    }
    private func configureSearch() {
        searchController.searchResultsUpdater = self
        searchController.obscuresBackgroundDuringPresentation = false
        searchController.searchBar.placeholder = "Search courses"
        navigationItem.searchController = searchController
        navigationItem.hidesSearchBarWhenScrolling = false
        definesPresentationContext = true
    }

    private func configureSummaryHeader() {
        summaryHeader.backgroundColor = .clear

        summaryLabel1.font = .systemFont(ofSize: 13, weight: .semibold)
        summaryLabel1.textColor = .secondaryLabel

        summaryLabel2.font = .systemFont(ofSize: 13, weight: .regular)
        summaryLabel2.textColor = .secondaryLabel

        hintLabel.text = "Don't see your course? Tap + to add it"
        hintLabel.font = .systemFont(ofSize: 16)
        hintLabel.textColor = .secondaryLabel
        hintLabel.textAlignment = .center

        let stack = UIStackView(arrangedSubviews: [summaryLabel1, summaryLabel2, hintLabel])
        stack.axis = .vertical
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false

        summaryHeader.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: summaryHeader.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: summaryHeader.trailingAnchor, constant: -16),
            stack.topAnchor.constraint(equalTo: summaryHeader.topAnchor, constant: 10),
            stack.bottomAnchor.constraint(equalTo: summaryHeader.bottomAnchor, constant: -10)
        ])

        summaryHeader.frame.size.height = 52
        tableView.tableHeaderView = summaryHeader
    }

    private func updateSummaryHeader() {
        let total         = all.count
        let builtInCount  = all.filter { CourseLibrary.shared.isBuiltIn(id: $0.id) }.count
        let importedCount = all.filter { CourseLibrary.shared.isOpenGolfImport(id: $0.id) }.count
        let customCount   = total - builtInCount - importedCount

#if DEBUG
        summaryLabel1.text = "Loaded courses: \(total)"
        var parts = ["Built-in: \(builtInCount)"]
        if importedCount > 0 { parts.append("Imported: \(importedCount)") }
        if customCount   > 0 { parts.append("Custom: \(customCount)") }
        summaryLabel2.text = parts.joined(separator: " • ")
#else
        summaryLabel1.text = nil
        summaryLabel2.text = nil
#endif

        summaryHeader.setNeedsLayout()
        summaryHeader.layoutIfNeeded()

        let target = CGSize(width: tableView.bounds.width, height: UIView.layoutFittingCompressedSize.height)
        let height = summaryHeader.systemLayoutSizeFitting(target).height

        if summaryHeader.frame.height != height {
            var frame = summaryHeader.frame
            frame.size.height = height
            summaryHeader.frame = frame
            tableView.tableHeaderView = summaryHeader
        }
    }

    // MARK: - Data

    private func reloadCourses() {
        all = CourseLibrary.shared.allSorted()
        applySearchSortAndFilter()
        updateSummaryHeader()
    }

    // MARK: - Filter Menu

    @objc private func filterTapped() {
        let ac = UIAlertController(title: "Sort / Filter", message: nil, preferredStyle: .actionSheet)

        ac.addAction(UIAlertAction(
            title: sortMode == .groupedLocation ? "✓ Sort: Grouped (Location)" : "Sort: Grouped (Location)",
            style: .default
        ) { [weak self] _ in
            self?.sortMode = .groupedLocation
            self?.applySearchSortAndFilter()
        })

        ac.addAction(UIAlertAction(
            title: sortMode == .nameAZ ? "✓ Sort: Name (A–Z)" : "Sort: Name (A–Z)",
            style: .default
        ) { [weak self] _ in
            self?.sortMode = .nameAZ
            self?.applySearchSortAndFilter()
        })

        ac.addAction(UIAlertAction(
            title: sortMode == .groupedArchitect ? "✓ Sort: By Architect" : "Sort: By Architect",
            style: .default
        ) { [weak self] _ in
            self?.sortMode = .groupedArchitect
            self?.applySearchSortAndFilter()
        })

        ac.addAction(UIAlertAction(
            title: activeFilter == .all ? "✓ Filter: All Courses" : "Filter: All Courses",
            style: .default
        ) { [weak self] _ in
            self?.activeFilter = .all
            self?.applySearchSortAndFilter()
        })

        ac.addAction(UIAlertAction(
            title: activeFilter == .resort ? "✓ Type: Resort" : "Type: Resort",
            style: .default
        ) { [weak self] _ in
            self?.activeFilter = .resort
            self?.applySearchSortAndFilter()
        })

        ac.addAction(UIAlertAction(
            title: activeFilter == .privateClub ? "✓ Type: Private" : "Type: Private",
            style: .default
        ) { [weak self] _ in
            self?.activeFilter = .privateClub
            self?.applySearchSortAndFilter()
        })

        ac.addAction(UIAlertAction(
            title: activeFilter == .publicCourse ? "✓ Type: Public" : "Type: Public",
            style: .default
        ) { [weak self] _ in
            self?.activeFilter = .publicCourse
            self?.applySearchSortAndFilter()
        })

        ac.addAction(UIAlertAction(
            title: activeFilter == .rtj ? "✓ Special: RTJ Trail" : "Special: RTJ Trail",
            style: .default
        ) { [weak self] _ in
            self?.activeFilter = .rtj
            self?.applySearchSortAndFilter()
        })

        ac.addAction(UIAlertAction(
            title: activeFilter == .resortBrand ? "✓ Special: Resort Brand" : "Special: Resort Brand",
            style: .default
        ) { [weak self] _ in
            self?.activeFilter = .resortBrand
            self?.applySearchSortAndFilter()
        })

        ac.addAction(UIAlertAction(
            title: activeFilter == .custom ? "✓ Filter: Custom" : "Filter: Custom",
            style: .default
        ) { [weak self] _ in
            self?.activeFilter = .custom
            self?.applySearchSortAndFilter()
        })

        ac.addAction(UIAlertAction(
            title: locationGrouping == .state ? "✓ Group By: State" : "Group By: State",
            style: .default
        ) { [weak self] _ in
            self?.locationGrouping = .state
            self?.sortMode = .groupedLocation
            self?.applySearchSortAndFilter()
        })

        ac.addAction(UIAlertAction(
            title: locationGrouping == .region ? "✓ Group By: Region" : "Group By: Region",
            style: .default
        ) { [weak self] _ in
            self?.locationGrouping = .region
            self?.sortMode = .groupedLocation
            self?.applySearchSortAndFilter()
        })

        ac.addAction(UIAlertAction(title: "Cancel", style: .cancel))

        if let pop = ac.popoverPresentationController {
            pop.barButtonItem = navigationItem.rightBarButtonItems?.last
        }

        present(ac, animated: true)
    }

    // MARK: - Search / Sort / Filter

    private func applySearchSortAndFilter() {
        let q = searchText.lowercased()

        var working = all.filter { course in
            guard !q.isEmpty else { return true }

            return course.name.lowercased().contains(q)
                || (course.state ?? "").lowercased().contains(q)
                || (course.country ?? "").lowercased().contains(q)
                || (course.region ?? "").lowercased().contains(q)
                || (course.type ?? "").lowercased().contains(q)
                || (course.architect ?? "").lowercased().contains(q)
        }

        working = working.filter { matchesFilter($0) }
        filtered = working

        // All non-built-in courses (custom + imported) appear in "My Courses" at the top.
        let myCourses = working.filter { !CourseLibrary.shared.isBuiltIn(id: $0.id) }
        let rest       = working.filter {  CourseLibrary.shared.isBuiltIn(id: $0.id) }

        switch sortMode {
        case .nameAZ:
            let sorted = rest.sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
            sections = myCourses.isEmpty ? [("All Courses", sorted)]
                                         : [("My Courses", myCourses), ("All Courses", sorted)]
            collapsedSections = []

        case .groupedLocation:
            buildSections(from: rest)
            if !myCourses.isEmpty { sections.insert(("My Courses", myCourses), at: 0) }
            collapsedSections = Set(sections.indices.dropFirst(myCourses.isEmpty ? 0 : 1))

        case .groupedArchitect:
            buildArchitectSections(from: rest)
            if !myCourses.isEmpty { sections.insert(("My Courses", myCourses), at: 0) }
            collapsedSections = Set(sections.indices.dropFirst(myCourses.isEmpty ? 0 : 1))
        }

        tableView.reloadData()
        updateSummaryHeader()
    }

    private func matchesFilter(_ course: CourseProfile) -> Bool {
        switch activeFilter {
        case .all:
            return true
        case .resort:
            return normalizedType(course.type) == "Resort"
        case .privateClub:
            return normalizedType(course.type) == "Private"
        case .publicCourse:
            return normalizedType(course.type) == "Public"
        case .rtj:
            return isRTJCourse(course)
        case .resortBrand:
            return resortBrandName(for: course) != nil
        case .trump:
            return isTrumpCourse(course)
        case .omni:
            return isOmniCourse(course)
        case .custom:
            return !CourseLibrary.shared.isBuiltIn(id: course.id)
        }
    }
    // MARK: - Grouping

    private func buildSections(from courses: [CourseProfile]) {
        var grouped: [String: [CourseProfile]] = [:]

        for course in courses {
            let country = cleaned(course.country)
            let state = cleaned(course.state)
            let region = cleaned(course.region)

            let sectionTitle: String

            // International always grouped by country
            if !(country.isEmpty || country.caseInsensitiveCompare("USA") == .orderedSame) {
                let internationalCountry = country.isEmpty ? "Unknown" : country
                sectionTitle = "International • \(internationalCountry)"
            } else {
                // USA courses
                let stateTitle = state.isEmpty ? "Unknown" : state

                if locationGrouping == .region, !region.isEmpty {
                    // Region is only shown as a subcategory of state
                    sectionTitle = "\(stateTitle) • \(region)"
                } else {
                    sectionTitle = stateTitle
                }
            }

            grouped[sectionTitle, default: []].append(course)
        }

        let titles = grouped.keys.sorted { lhs, rhs in
            func rank(_ title: String) -> Int {
                if title == "Unknown" { return 98 }
                if title.hasPrefix("International • ") { return 99 }
                return 10
            }

            let lRank = rank(lhs)
            let rRank = rank(rhs)

            if lRank != rRank { return lRank < rRank }

            // Keep state groups together nicely
            let lBase = lhs.components(separatedBy: " • ").first ?? lhs
            let rBase = rhs.components(separatedBy: " • ").first ?? rhs

            if lBase != rBase {
                return lBase.localizedCaseInsensitiveCompare(rBase) == .orderedAscending
            }

            return lhs.localizedCaseInsensitiveCompare(rhs) == .orderedAscending
        }

        sections = titles.map { title in
            let items = (grouped[title] ?? []).sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
            return (title: title, items: items)
        }
    }
    private func buildArchitectSections(from courses: [CourseProfile]) {
        var grouped: [String: [CourseProfile]] = [:]

        for course in courses {
            let key = primaryArchitect(for: course)
            grouped[key, default: []].append(course)
        }

        let unknown = "Unknown Architect"
        let titles = grouped.keys.sorted { lhs, rhs in
            if lhs == unknown { return false }
            if rhs == unknown { return true }
            return lastName(of: lhs).localizedCaseInsensitiveCompare(lastName(of: rhs)) == .orderedAscending
        }

        sections = titles.map { title in
            let items = (grouped[title] ?? []).sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
            return (title: title, items: items)
        }
    }

    private func primaryArchitect(for course: CourseProfile) -> String {
        guard let raw = course.architect, !raw.trimmingCharacters(in: .whitespaces).isEmpty else {
            return "Unknown Architect"
        }
        let primary = raw
            .components(separatedBy: CharacterSet(charactersIn: "&/"))
            .first?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? raw
        return primary.isEmpty ? "Unknown Architect" : primary
    }

    private func lastName(of name: String) -> String {
        name.components(separatedBy: " ").last ?? name
    }

    // MARK: - Helpers
    private func isTrumpCourse(_ course: CourseProfile) -> Bool {
        let name = course.name.lowercased()
        return name.contains("trump")
    }

    private func isOmniCourse(_ course: CourseProfile) -> Bool {
        let name = course.name.lowercased()
        return name.contains("omni")
    }
    private func cleaned(_ value: String?) -> String {
        (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func normalizedType(_ raw: String?) -> String {
        let value = cleaned(raw).lowercased()

        switch value {
        case "resort":
            return "Resort"
        case "private":
            return "Private"
        case "public", "daily-fee", "daily fee", "municipal", "semi-private", "semi private":
            return "Public"
        default:
            return cleaned(raw)
        }
    }

    private func isRTJCourse(_ course: CourseProfile) -> Bool {
        let name = course.name.lowercased()
        let type = (course.type ?? "").lowercased()

        return type.contains("rtj")
            || name.contains("rtj")
            || name.contains("robert trent jones")
    }

    private func resortBrandName(for course: CourseProfile) -> String? {
        let name = course.name.lowercased()

        let brands = [
            "omni": "Omni",
            "pinehurst": "Pinehurst",
            "bandon": "Bandon",
            "streamsong": "Streamsong",
            "trump": "Trump",
            "kiawah": "Kiawah",
            "boyne": "Boyne",
            "kohler": "Kohler",
            "sea island": "Sea Island",
            "sand valley": "Sand Valley",
            "big cedar": "Big Cedar"
        ]

        for (key, brand) in brands {
            if name.contains(key) {
                return brand
            }
        }
        return nil
    }

    // MARK: - Actions

    @objc private func cancelTapped() {
        if let nav = navigationController, nav.viewControllers.count > 1 {
            nav.popViewController(animated: true)
        } else {
            dismiss(animated: true)
        }
    }

    @objc private func addTapped() {
        let ac = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
        ac.addAction(UIAlertAction(title: "Search Online Courses…", style: .default) { [weak self] _ in
            self?.presentCourseSearch()
        })
        if !hidesCreateCustomCourse {
            ac.addAction(UIAlertAction(title: "Create Custom Course", style: .default) { [weak self] _ in
                self?.onTapAddCourse?()
            })
        }
        ac.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let pop = ac.popoverPresentationController {
            pop.barButtonItem = navigationItem.rightBarButtonItems?.first
        }
        present(ac, animated: true)
    }

    private func presentCourseSearch() {
        let search = CourseSearchViewController()
        search.delegate = self
        let nav = UINavigationController(rootViewController: search)
        present(nav, animated: true)
    }

    private func course(at indexPath: IndexPath) -> CourseProfile {
        sections[indexPath.section].items[indexPath.row]
    }

    private func setHomeCourse(_ id: UUID) {
        ProfileStore.homeCourseID = id.uuidString
    }

    // MARK: - Table View

    override func numberOfSections(in tableView: UITableView) -> Int {
        sections.count
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? { nil }

    override func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        guard sortMode == .groupedLocation || sortMode == .groupedArchitect else {
            let label = UILabel()
            label.text = sections[section].title
            label.font = .preferredFont(forTextStyle: .footnote)
            label.textColor = .secondaryLabel
            return label
        }
        let header = UIView()
        header.backgroundColor = .clear

        let chevron = UIImageView(image: UIImage(systemName: collapsedSections.contains(section) ? "chevron.right" : "chevron.down"))
        chevron.tintColor = .secondaryLabel
        chevron.translatesAutoresizingMaskIntoConstraints = false
        chevron.contentMode = .scaleAspectFit

        let label = UILabel()
        label.text = sections[section].title
        label.font = UIFont.systemFont(ofSize: 13, weight: .semibold)
        label.textColor = .secondaryLabel
        label.translatesAutoresizingMaskIntoConstraints = false

        let count = UILabel()
        count.text = "\(sections[section].items.count)"
        count.font = UIFont.systemFont(ofSize: 12, weight: .regular)
        count.textColor = .tertiaryLabel
        count.translatesAutoresizingMaskIntoConstraints = false

        header.addSubview(chevron)
        header.addSubview(label)
        header.addSubview(count)

        var trailingAnchor = header.trailingAnchor

        if sortMode == .groupedArchitect {
            let infoBtn = UIButton(type: .system)
            infoBtn.setImage(UIImage(systemName: "person.text.rectangle"), for: .normal)
            infoBtn.tintColor = .systemBlue
            infoBtn.tag = section
            infoBtn.addTarget(self, action: #selector(architectHeaderInfoTapped(_:)), for: .touchUpInside)
            infoBtn.translatesAutoresizingMaskIntoConstraints = false
            header.addSubview(infoBtn)
            NSLayoutConstraint.activate([
                infoBtn.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -12),
                infoBtn.centerYAnchor.constraint(equalTo: header.centerYAnchor),
                infoBtn.widthAnchor.constraint(equalToConstant: 28),
                infoBtn.heightAnchor.constraint(equalToConstant: 28),
            ])
            trailingAnchor = infoBtn.leadingAnchor
        }

        NSLayoutConstraint.activate([
            chevron.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 16),
            chevron.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            chevron.widthAnchor.constraint(equalToConstant: 12),
            chevron.heightAnchor.constraint(equalToConstant: 12),

            label.leadingAnchor.constraint(equalTo: chevron.trailingAnchor, constant: 6),
            label.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -6),

            count.leadingAnchor.constraint(equalTo: label.trailingAnchor, constant: 6),
            count.centerYAnchor.constraint(equalTo: header.centerYAnchor),
        ])

        let tap = SectionTapGesture(target: self, action: #selector(sectionHeaderTapped(_:)))
        tap.section = section
        header.addGestureRecognizer(tap)
        header.isUserInteractionEnabled = true

        return header
    }

    @objc private func architectHeaderInfoTapped(_ sender: UIButton) {
        let title = sections[sender.tag].title
        let courses = ArchitectLibrary.coursesForSection(primaryName: title)
        let profile = ArchitectLibrary.profile(name: title, courses: courses)
        navigationController?.pushViewController(ArchitectProfileViewController(profile: profile), animated: true)
    }

    override func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat { 32 }

    @objc private func sectionHeaderTapped(_ gesture: SectionTapGesture) {
        let section = gesture.section
        if collapsedSections.contains(section) {
            collapsedSections.remove(section)
        } else {
            collapsedSections.insert(section)
        }
        tableView.reloadSections(IndexSet(integer: section), with: .automatic)
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        collapsedSections.contains(section) ? 0 : sections[section].items.count
    }

    override func tableView(_ tableView: UITableView,
                            cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let reuseID = "CourseCell"
        let cell = tableView.dequeueReusableCell(withIdentifier: reuseID)
            ?? UITableViewCell(style: .subtitle, reuseIdentifier: reuseID)

        let course = course(at: indexPath)
        let isBuiltIn = CourseLibrary.shared.isBuiltIn(id: course.id)
        let isSelectedCourse = (course.id == CourseLibrary.shared.selectedCourseID)

        cell.textLabel?.text = course.name
        cell.textLabel?.font = .systemFont(ofSize: 17, weight: .semibold)

        var parts: [String] = []
        parts.append(isBuiltIn ? "Built-in" : "Custom")

        let type = normalizedType(course.type)
        if !type.isEmpty {
            parts.append(type)
        }

        if let region = course.region, !region.isEmpty, locationGrouping == .region {
            parts.append(region)
        } else if let state = course.state, !state.isEmpty {
            parts.append(state)
        }

        if !(course.teeSets?.isEmpty ?? true) {
            parts.append("Alt Tees")
        }

        cell.detailTextLabel?.text = parts.joined(separator: " • ")
        cell.detailTextLabel?.textColor = .secondaryLabel
        cell.detailTextLabel?.numberOfLines = 2

        if course.id == homeCourseUUID {
            cell.imageView?.image = UIImage(systemName: "star.fill")
            cell.imageView?.tintColor = .systemYellow
        } else {
            cell.imageView?.image = nil
        }

        cell.accessoryType = .none
        cell.accessoryView = makeAccessoryView(for: course, isSelected: isSelectedCourse)

        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)

        let c = course(at: indexPath)
        showCourseOptions(c)
    }

    override func tableView(_ tableView: UITableView,
                            leadingSwipeActionsConfigurationForRowAt indexPath: IndexPath)
    -> UISwipeActionsConfiguration? {
        let c = course(at: indexPath)

        let home = UIContextualAction(style: .normal, title: "Home") { [weak self] _, _, done in
            self?.setHomeCourse(c.id)
            tableView.reloadData()
            done(true)
        }

        home.backgroundColor = .systemYellow
        home.image = UIImage(systemName: "star.fill")

        let config = UISwipeActionsConfiguration(actions: [home])
        config.performsFirstActionWithFullSwipe = false
        return config
    }

    override func tableView(_ tableView: UITableView,
                            trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath)
    -> UISwipeActionsConfiguration? {
        let c = course(at: indexPath)

        let info = UIContextualAction(style: .normal, title: "Info") { [weak self] _, _, done in
            self?.showCourseInfo(c)
            done(true)
        }
        info.backgroundColor = .systemTeal
        info.image = UIImage(systemName: "info.circle")

        let edit = UIContextualAction(style: .normal, title: "Edit") { [weak self] _, _, done in
            self?.editCourse(c)
            done(true)
        }
        edit.backgroundColor = .systemBlue
        edit.image = UIImage(systemName: "pencil")

        let delete = UIContextualAction(style: .destructive, title: "Delete") { [weak self] _, _, done in
            guard let self else {
                done(false)
                return
            }

            if CourseLibrary.shared.isBuiltIn(id: c.id) {
                let ac = UIAlertController(
                    title: "Can't Delete",
                    message: "\(c.name) is a built-in course.",
                    preferredStyle: .alert
                )
                ac.addAction(UIAlertAction(title: "OK", style: .default) { _ in done(false) })
                self.present(ac, animated: true)
                return
            }

            self.confirmDeleteCourse(c) { didDelete in
                done(didDelete)
            }
        }
        delete.image = UIImage(systemName: "trash")

        let editCopy = UIContextualAction(style: .normal, title: "Edit / Save") { [weak self] _, _, done in
            self?.editCourse(c)
            done(true)
        }
        editCopy.backgroundColor = .systemBlue
        editCopy.image = UIImage(systemName: "pencil")

        let isBuiltIn = CourseLibrary.shared.isBuiltIn(id: c.id)
        let actions: [UIContextualAction] = isBuiltIn ? [editCopy, info] : [delete, edit, info]
        let config = UISwipeActionsConfiguration(actions: actions)
        config.performsFirstActionWithFullSwipe = false
        return config
    }

    // MARK: - Accessory View
    private func showCourseOptions(_ course: CourseProfile) {
        let ac = UIAlertController(
            title: course.name,
            message: "Choose how you'd like to use this course.",
            preferredStyle: .actionSheet
        )

        ac.addAction(UIAlertAction(title: "Play This Course", style: .default) { _ in
            self.onPickCourse?(course.id)
        })

        ac.addAction(UIAlertAction(title: "⭐ Set as Home Course", style: .default) { _ in
            self.setHomeCourse(course.id)
            self.onPickCourse?(course.id)
        })

        ac.addAction(UIAlertAction(title: "Edit / View Scorecard", style: .default) { [weak self] _ in
            self?.editCourse(course)
        })

        ac.addAction(UIAlertAction(title: "Cancel", style: .cancel))

        if let pop = ac.popoverPresentationController {
            pop.sourceView = self.view
            pop.sourceRect = CGRect(x: self.view.bounds.midX, y: self.view.bounds.midY, width: 1, height: 1)
        }

        present(ac, animated: true)
    }
    private func makeAccessoryView(for course: CourseProfile, isSelected: Bool) -> UIView? {
        if let promo = course.promo, promo.isActive, promo.type == .deal {
            let label = UILabel(frame: CGRect(x: 0, y: 0, width: 58, height: 24))
            label.font = .systemFont(ofSize: 10, weight: .bold)
            label.textAlignment = .center
            label.layer.cornerRadius = 7
            label.clipsToBounds = true
            label.text = "DEAL"
            label.backgroundColor = .systemGreen
            label.textColor = .white
            return label
        }

        guard isSelected else { return nil }

        let iv = UIImageView(image: UIImage(systemName: "checkmark"))
        iv.tintColor = .systemBlue
        iv.contentMode = .scaleAspectFit
        iv.frame = CGRect(x: 0, y: 0, width: 18, height: 18)
        return iv
    }

    // MARK: - Course Actions

    private func editCourse(_ course: CourseProfile) {
        let sb = UIStoryboard(name: "Main", bundle: nil)
        let vc = sb.instantiateViewController(withIdentifier: "CourseSetupVC") as! CourseSetupViewController
        vc.loadCourseID = course.id
        navigationController?.pushViewController(vc, animated: true)
    }

    private static let validStateCodes: Set<String> = [
        "AL","AK","AZ","AR","CA","CO","CT","DE","FL","GA",
        "HI","ID","IL","IN","IA","KS","KY","LA","ME","MD",
        "MA","MI","MN","MS","MO","MT","NE","NV","NH","NJ",
        "NM","NY","NC","ND","OH","OK","OR","PA","RI","SC",
        "SD","TN","TX","UT","VT","VA","WA","WV","WI","WY",
        "DC","GU","PR","VI","AS","MP"
    ]

    private func presentImportedCourseEditor(for course: CourseProfile) {
        let ac = UIAlertController(title: "Edit Course", message: nil, preferredStyle: .alert)
        ac.addTextField { tf in
            tf.text = course.name
            tf.placeholder = "Course name"
            tf.autocapitalizationType = .words
            tf.returnKeyType = .next
        }
        ac.addTextField { tf in
            tf.text = course.state
            tf.placeholder = "State (e.g. IL)"
            tf.autocapitalizationType = .allCharacters
            tf.returnKeyType = .done
        }
        ac.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        ac.addAction(UIAlertAction(title: "Save", style: .default) { [weak self] _ in
            guard let self else { return }
            let newName  = ac.textFields?[0].text?.trimmingCharacters(in: .whitespaces) ?? ""
            guard !newName.isEmpty else { return }
            let rawState = ac.textFields?[1].text?.trimmingCharacters(in: .whitespaces).uppercased() ?? ""
            if !rawState.isEmpty && !Self.validStateCodes.contains(rawState) {
                let err = UIAlertController(
                    title: "Invalid State",
                    message: "\"\(rawState)\" is not a recognised US state or territory code. Enter a 2-letter code like IL, or leave it blank.",
                    preferredStyle: .alert)
                err.addAction(UIAlertAction(title: "OK", style: .default))
                self.present(err, animated: true)
                return
            }
            var updated = course
            updated.name  = newName
            updated.state = rawState.isEmpty ? nil : rawState
            CourseLibrary.shared.upsert(updated)
            self.reloadCourses()
        })
        present(ac, animated: true)
    }

    private func confirmDeleteCourse(_ course: CourseProfile, completion: @escaping (Bool) -> Void) {
        if course.name.caseInsensitiveCompare("WolfMore") == .orderedSame {
            let ac = UIAlertController(
                title: "Can’t Delete",
                message: "WolfMore is the built-in default.",
                preferredStyle: .alert
            )
            ac.addAction(UIAlertAction(title: "OK", style: .default) { _ in completion(false) })
            present(ac, animated: true)
            return
        }

        let ac = UIAlertController(
            title: "Delete \(course.name)?",
            message: "This removes the course from your device.",
            preferredStyle: .alert
        )

        ac.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in completion(false) })

        ac.addAction(UIAlertAction(title: "Delete", style: .destructive) { [weak self] _ in
            guard let self else {
                completion(false)
                return
            }

            if ProfileStore.homeCourseID == course.id.uuidString {
                ProfileStore.homeCourseID = ""
            }

            CourseLibrary.shared.delete(id: course.id)
            self.reloadCourses()
            completion(true)
        })

        present(ac, animated: true)
    }

    private func showCourseInfo(_ c: CourseProfile) {
        var lines: [String] = []

        if let notes = c.notes, !notes.isEmpty { lines.append(notes) }
        if let type = c.type, !type.isEmpty { lines.append("Type: \(type)") }
        if let architect = c.architect, !architect.isEmpty { lines.append("Architect: \(architect)") }
        if let state = c.state, !state.isEmpty { lines.append("State: \(state)") }
        if let country = c.country, !country.isEmpty { lines.append("Country: \(country)") }
        if let address = c.address, !address.isEmpty { lines.append("Address: \(address)") }
        if let phone = c.phone, !phone.isEmpty { lines.append("Phone: \(phone)") }
        if let website = c.website, !website.isEmpty { lines.append("Website: \(website)") }
        if c.isWolfApproved == true { lines.append("WolfMore Approved") }

        let message = lines.isEmpty ? "No extra course details yet." : lines.joined(separator: "\n")

        let ac = UIAlertController(title: c.name, message: message, preferredStyle: .actionSheet)

        if let phone = c.phone?.trimmingCharacters(in: .whitespacesAndNewlines), !phone.isEmpty {
            ac.addAction(UIAlertAction(title: "Call Course", style: .default) { _ in
                let cleaned = phone.filter { "0123456789+".contains($0) }
                if let url = URL(string: "tel://\(cleaned)"), UIApplication.shared.canOpenURL(url) {
                    UIApplication.shared.open(url)
                }
            })
        }

        if let website = c.website?.trimmingCharacters(in: .whitespacesAndNewlines), !website.isEmpty {
            ac.addAction(UIAlertAction(title: "Open Website", style: .default) { _ in
                var text = website
                if !text.lowercased().hasPrefix("http://") && !text.lowercased().hasPrefix("https://") {
                    text = "https://\(text)"
                }
                if let url = URL(string: text), UIApplication.shared.canOpenURL(url) {
                    UIApplication.shared.open(url)
                }
            })
        }

        if let address = c.address?.trimmingCharacters(in: .whitespacesAndNewlines), !address.isEmpty {
            ac.addAction(UIAlertAction(title: "Open in Maps", style: .default) { _ in
                let encoded = address.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? address
                if let url = URL(string: "http://maps.apple.com/?q=\(encoded)"),
                   UIApplication.shared.canOpenURL(url) {
                    UIApplication.shared.open(url)
                }
            })
        }

        if let architect = c.architect, !architect.isEmpty {
            ac.addAction(UIAlertAction(title: "View Architect Profile", style: .default) { [weak self] _ in
                let courses = ArchitectLibrary.coursesForExact(name: architect)
                let profile = ArchitectLibrary.profile(name: architect, courses: courses)
                self?.navigationController?.pushViewController(
                    ArchitectProfileViewController(profile: profile), animated: true)
            })
        }

        ac.addAction(UIAlertAction(title: "Close", style: .cancel))

        if let pop = ac.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
            pop.permittedArrowDirections = []
        }

        present(ac, animated: true)
    }

    // MARK: - Search Updating

    func updateSearchResults(for searchController: UISearchController) {
        applySearchSortAndFilter()
    }
}

// MARK: - CourseSearchDelegate

extension CoursePickerViewController: CourseSearchDelegate {
    func courseSearchDidImport(_ course: CourseProfile) {
        reloadCourses()
        onPickCourse?(course.id)
    }
}

private final class SectionTapGesture: UITapGestureRecognizer {
    var section: Int = 0
}
