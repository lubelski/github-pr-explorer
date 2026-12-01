import CryptoKit
import Foundation

/// The files written into a new configuration folder besides the settings.
enum ConfigurationReadme {
    /// `README.md`, for a person or an agent who opens the folder. It says what the folder is
    /// and points at `configuration-guide` for the details, which are built from the app's own
    /// definitions and so cannot fall behind it the way a copy here did.
    ///
    /// When this text changes, add the digest of the text it replaces to `earlierTextDigests`,
    /// so folders that still hold the earlier one get the new one. A test fails until that is
    /// done.
    static let text = """
        # PR Inspector configuration

        Everything you can configure in PR Inspector is a file in this folder. The app's
        Settings writes these same files, so you, an editor, or a coding agent can change
        them directly. The app watches the folder and applies a change as soon as it is saved.

        ## Start here: the configuration guide

        The app ships a command line tool, `pr-inspector-ctl`, inside the app, at
        `Contents/Helpers/pr-inspector-ctl`. Settings, Command Line Tool shows its full path
        and an MCP server configuration to copy. Run:

            pr-inspector-ctl configuration-guide

        It prints everything there is to configure: each file, every filter field and value,
        the sort and grouping keys, every setting with its values and default, which command
        changes each, and how to go from the placeholder pull requests to real ones from
        GitHub. `--json` prints the same as JSON.

        The same tool is an MCP server, `pr-inspector-ctl mcp`. An agent connected to it
        should call the `configuration_guide` tool first.

        ## Files

        - `settings.json`: the general settings.
        - `lists.json`: the lists in the main window's navigation list, in order, below Pull
          Requests, with the sort and grouping of Pull Requests itself.
        - `shorthands.json`: short names drawn in place of repositories, people and
          organizations. Missing means none.
        - `file-kinds.json`: the kinds of file, such as Tests and Docs, with their icons and
          path patterns, and the size breakdowns the list's Size column can show, made of them.
          Missing means the ones the app ships. Which breakdown shows is in `settings.json`.
        - `README.md`: this file. Not configuration.

        The JSON Schemas for each are in the app's repository, under `schemas/`. A folder made
        by an earlier version may also hold files the app no longer reads, such as
        `stars.json` or `layouts/`. They do nothing, and you can delete them.

        Pull request data fetched from GitHub is never kept here. It is a cache in the `index`
        folder next to this one, and deleting that folder is always safe.

        ## When a file is wrong

        A file that does not validate is not applied. The app keeps using the last version that
        worked and shows the problem in Settings, with the file, where in it, and what is wrong.
        Check your work with:

            pr-inspector-ctl config validate

        ## History

        This folder is a git repository. Every valid change is committed, whoever made it, with
        a message that says what changed and who made it, such as "Settings window", "edited on
        disk", "ctl" or "MCP". To see and bring back versions:

            pr-inspector-ctl config history
            pr-inspector-ctl config diff <version>
            pr-inspector-ctl config restore <version> [file]

        Restoring adds a new version, so nothing is lost. Settings, History does the same.

        ## This file

        The app wrote this file. When a later version of the app has a newer text, it replaces
        this file at launch, or before `pr-inspector-ctl` makes a change, and records that as a
        version. It does so only while the file is exactly a text the app wrote: once you edit
        it, the app leaves it alone.
        """

    /// SHA-256 digests of every text earlier versions of the app wrote as `README.md`, from the
    /// first on 2026-11-25 to the one before this. A README that is exactly one of these was
    /// written by the app and never edited, so the app may replace it with `text`.
    static let earlierTextDigests: Set<String> = [
        "9c0fb0475f9e9e1d98ac68587a6cae6dccc0f3c7cb335816f91aa12b5354b537",
        "9cfa2d19ac296f0573172e15747f7b7b8745a2644739453b7547ba7952aa5647",
        "32020d3ed0791849bf5ea0f9732b5ce35d02bf50925af59d9ed02ecc12a9c0d4",
        "ff260f69c89eb427c5e4cb9dfcadd83e981c0201d2cd3ec64e96c4a9fdca4610",
        "9b1b32d799837ff57de90ef48105379a8c8b74dde11ea3061bbcef2f21af1dbb",
        "67323e785b2cdbcc52e5d25aa422c3894a38c66327adeb198d11dd9cbe113e82",
        "cd07f0d8a8e9da42f24765b7efd3e4ac3209a26acb58c0390aa456c5d116e0c3",
        "ed12c2bb3954c3db76e9c950d594dabea0ac354efe0cfefcf0492986d2ac705e",
        "239e7cfecb1776ab1bed40338f3942c491f18f5b5076113bb1029aa62e564d05",
        "fc00421a66283b571480c04293882f31cb3d8abbdfc293da0800d58d7338c635",
        "e8f102f244efc5277ea9625ae399ea41dd690881c87a3b0d74dd8502c4e9b9af",
        "7435101d2c214f7198fe31f12a9a7a5a76f06ce18e037a70a84f9ffe1dd061a6",
        "c2e7dd1e628d8f817c5d0b5197ab35f1976747473683d6380c1521c95a0e49ab",
        "af0542f2732738392f1dce4268e1d90caf680a7b0490bc302d5309cf9cc511f7",
        "c883c46d229cda2d9fa7c0885d03a8dc13e3a711d5cbe8dfad76d231d699c689",
        "26a5c7839f161775cea530ac0d663102eaa4458b68597ea1469edac821bbac7f",
        "95e0588f64302d89e0aa699a1fb6b2f050e80baa71b40a9ac0bd2d66a1b36741",
        "e198ed84aafbc1f522cf993a5ed49add088a5b84f9965d344742316b19db77eb",
        "3264bfc81428464824204180e739de33d2fba79646dd9986d6c64bb0041244b5",
        "ac07c0e18f9e1a128f9d8e316647b5152df2145e680ffdabfd8720d1b680cf46",
    ]

    static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// `.gitignore`: files that are never configuration.
    static let gitignore = """
        .DS_Store
        *.swp
        *~

        """
}
