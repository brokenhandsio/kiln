extension Language {
    public static func french(isDefault: Bool = false) -> Self {
        .init(
            .french,
            isDefault: isDefault,
            localisation: .french()
        )
    }
}

extension LocalisationConfiguration {
    public static func french() -> Self {
        .init(
            searchPlaceholder: "Rechercher",
            searchNoResults: "Aucun résultat",
            searchResultsCount: "{count} résultats trouvés",
            searchPrompt: "Écrivez ce que vous cherchez",
            tableOfContentsTitle: "Sur cette page",
            previousPage: "Précédent",
            nextPage: "Suivant",
            editPage: "Modifier cette page",
            fallbackTitle: "Traduction non disponible",
            fallbackMessage: "Cette page n'a pas encore été traduite, vous consultez actuellement sa langue principale.",
            notFoundTitle: "Page introuvable",
            notFoundMessage: "La page que vous cherchez à afficher n’existe pas.",
            notFoundLink: "Revenir à l’accueil.",
            toggleNavigation: "Afficher/Masquer le menu de navigation",
            toggleColourScheme: "Changer les couleurs du thème",
            skipToContent: "Aller au contenu",
            oldVersionMessage: "Vous consultez la documentation d'une ancienne version.",
            oldVersionLink: "Consulter la dernière version",
            preReleaseMessage: "Vous consultez la documentation d'une version qui n'est pas encore stable",
            preReleaseLink: "Consulter la dernière version stable",
            home: "Accueil",
            store: "Boutique",
            blog: "Blog",
            showcase: "Mise en avant",
            team: "L'équipe",
            help: "Aide",
            pressKit: "Kit de presse",
            community: "Communauté",
            resources: "Ressources",
            language: "Langue",
            version: "Version",
            theme: "Thème",
            lightTheme: "Clair",
            darkTheme: "Sombre",
            systemTheme: "Système"
        )
    }
}