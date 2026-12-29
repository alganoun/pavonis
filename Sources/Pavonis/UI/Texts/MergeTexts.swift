import GitLab

/// The sheet that merges a merge request.
enum MergeTexts {
    static var prepare: String { translated(french: "Préparer la fusion", english: "Prepare the merge") }
    static var reading: String {
        translated(french: "Lecture de la merge request…", english: "Reading the merge request…")
    }
    static var hasChanged: String {
        translated(
            french: "La merge request a changé. Rien n’a été fusionné.",
            english: "The merge request has changed. Nothing was merged.")
    }

    static var squash: String {
        translated(french: "Regrouper les commits en un seul", english: "Squash the commits into one")
    }
    static var alwaysSquashes: String {
        translated(french: "Le projet l’impose.", english: "The project requires it.")
    }
    static var neverSquashes: String {
        translated(french: "Le projet ne le permet pas.", english: "The project does not allow it.")
    }
    static func deleteBranch(_ branch: String) -> String {
        translated(
            french: "Supprimer la branche \(branch) après la fusion",
            english: "Delete the branch \(branch) after the merge")
    }
    static var mergeMessage: String {
        translated(french: "Message du commit de fusion", english: "Message of the merge commit")
    }
    static func noMergeCommit(target: String) -> String {
        translated(
            french: "Aucun commit de fusion : \(target) avance jusqu’au dernier commit.",
            english: "No merge commit: \(target) moves forward to the last commit.")
    }
    static var squashMessage: String {
        translated(french: "Message du commit regroupé", english: "Message of the squash commit")
    }
    static var writtenByGitLab: String { translated(french: "GitLab l’écrit", english: "GitLab writes it") }
    static var writtenWithTemplate: String {
        translated(
            french: "GitLab l’écrit avec le modèle du projet",
            english: "GitLab writes it with the template of the project")
    }

    // The question before the merge.
    static func question(source: String, target: String) -> String {
        translated(french: "Fusionner \(source) dans \(target) ?", english: "Merge \(source) into \(target)?")
    }
    static func branchWillBeDeleted(_ branch: String) -> String {
        translated(
            french: "La branche \(branch) sera supprimée.", english: "The branch \(branch) will be deleted.")
    }
    static func branchWillBeKept(_ branch: String) -> String {
        translated(french: "La branche \(branch) sera gardée.", english: "The branch \(branch) will be kept.")
    }
    static var commitsAreKept: String {
        translated(french: "Les commits sont gardés tels quels.", english: "The commits are kept as they are.")
    }
    static var noMergeCommit: String {
        translated(french: "Aucun commit de fusion ne sera créé.", english: "No merge commit will be created.")
    }
    static var mergeCommitWithMessage: String {
        translated(french: "Un commit de fusion, avec ce message :", english: "A merge commit, with this message:")
    }
    static var squashedWithMessage: String {
        translated(
            french: "Les commits sont regroupés en un seul, avec ce message :",
            english: "The commits are squashed into one, with this message:")
    }
    static var messageByGitLab: String { translated(french: "Écrit par GitLab.", english: "Written by GitLab.") }
    static var cannotBeUndone: String {
        translated(french: "Pavonis ne peut pas annuler une fusion.", english: "Pavonis cannot undo a merge.")
    }

    static var merging: String { translated(french: "Fusion…", english: "Merging…") }
    static var merge: String { translated(french: "Fusionner", english: "Merge") }
    static var back: String { translated(french: "Retour", english: "Back") }
    static var goOn: String { translated(french: "Continuer", english: "Continue") }
}

extension MergeRequest {
    /// What says that there is nothing left to merge. Nil while it is open.
    var overWords: String? {
        switch state {
        case "opened": nil
        case "merged": translated(french: "Elle est fusionnée.", english: "It is merged.")
        case "closed":
            translated(french: "Elle a été fermée sans être fusionnée.", english: "It was closed without being merged.")
        case "locked": translated(french: "GitLab est en train de la fusionner.", english: "GitLab is merging it.")
        default: translated(french: "Elle n’est plus ouverte.", english: "It is no longer open.")
        }
    }
}

extension MergeSight {
    /// What says whether it can be merged, in the sheet. The pipeline and the approvals have rows of their own.
    func words(approvals: Approvals?) -> [String] {
        var words: [String] = []
        if canMerge == false {
            words.append(
                translated(french: "Ton compte ne peut pas la fusionner", english: "Your account cannot merge it"))
        }
        switch request.readiness {
        case nil:
            words.append(
                translated(
                    french: "GitLab ne dit pas si elle peut être fusionnée",
                    english: "GitLab does not say whether it can be merged"))
        case .draft:
            words.append(
                translated(
                    french: "C’est un brouillon : marque-la comme prête dans GitLab",
                    english: "It is a draft: mark it as ready in GitLab"))
        case .ready where !isMergeable:
            if canMerge != false {
                words.append(
                    translated(
                        french: "GitLab ne donne pas son dernier commit",
                        english: "GitLab does not give its last commit"))
            }
        default: if let missing = request.missing(approvals: approvals) { words.append(missing) }
        }
        return words
    }
}

extension MergeDifference {
    /// What the user is told, with the merge request as it is now.
    func line(_ now: MergeSight) -> String {
        let (source, target) = (now.request.sourceBranch, now.request.targetBranch)
        switch self {
        case .state: return translated(french: "Son état a changé.", english: "Its state has changed.")
        case .commits:
            return translated(
                french: "De nouveaux commits sont arrivés sur \(source).",
                english: "New commits have arrived on \(source).")
        case .source:
            return translated(
                french: "La branche source est maintenant \(source).", english: "The source branch is now \(source).")
        case .target:
            return translated(
                french: "La branche cible est maintenant \(target).", english: "The target branch is now \(target).")
        case .title: return translated(french: "Le titre a changé.", english: "The title has changed.")
        case .description:
            return translated(french: "La description a changé.", english: "The description has changed.")
        case .readiness:
            return translated(
                french: "Ce que GitLab demande avant de la fusionner a changé.",
                english: "What GitLab requires before the merge has changed.")
        case .canMerge:
            return translated(
                french: "Le droit de ton compte de la fusionner a changé.",
                english: "The right of your account to merge it has changed.")
        case .pipeline:
            let pipeline = now.pipeline?.state.pipelineTitle ?? PipelineTexts.noPipeline
            return translated(french: "\(pipeline) désormais.", english: "\(pipeline) now.")
        }
    }
}
