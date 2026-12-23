import Foundation

enum InnertubeParser {
  static func account(_ root: JSON) -> YouTubeAccount? {
    guard let header = root.values(named: "activeAccountHeaderRenderer").first,
      let name = header["accountName"]?.text(),
      !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    else { return nil }
    let email = header["email"]?.text() ?? ""
    let secondary =
      email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      ? header["channelHandle"]?.text() ?? "" : email
    let raw = header["accountPhoto"]?["thumbnails"]?.array?.last?["url"]?.string
    let photo = raw.flatMap { URL(string: $0.hasPrefix("//") ? "https:" + $0 : $0) }
    return YouTubeAccount(name: name, email: secondary, thumbnailURL: photo)
  }
  static func moodsAndGenres(_ root: JSON) -> [MoodGenreSection] {
    let tab = root["contents"]?["singleColumnBrowseResultsRenderer"]?["tabs"]?.array?.first
    let sections = tab?["tabRenderer"]?["content"]?["sectionListRenderer"]?["contents"]?.array ?? []
    let parsed = sections.compactMap { section -> MoodGenreSection? in
      guard let grid = section["gridRenderer"],
        let title = grid["header"]?["gridHeaderRenderer"]?["title"]?.text(), !title.isEmpty
      else { return nil }
      let items = (grid["items"]?.array ?? []).compactMap { item -> MoodGenre? in
        guard let button = item["musicNavigationButtonRenderer"],
          let endpoint = button["clickCommand"]?["browseEndpoint"]
            ?? button["navigationEndpoint"]?["browseEndpoint"],
          let browseId = endpoint["browseId"]?.string,
          let label = button["buttonText"]?.text(), !label.isEmpty
        else { return nil }
        let color = button["solid"]?["leftStripeColor"]
        let stripe =
          color?.string.flatMap(UInt32.init)
          ?? color?.numberValue.map { UInt32(truncatingIfNeeded: Int64($0)) }
        return MoodGenre(
          title: label, browseId: browseId, params: endpoint["params"]?.string, stripeColor: stripe)
      }
      return items.isEmpty ? nil : MoodGenreSection(title: title, items: items)
    }
    return parsed.enumerated().compactMap { index, section in
      let later = Set(parsed.dropFirst(index + 1).flatMap { $0.items.map(\.id) })
      guard section.title.lowercased() != "for you",
        !section.items.contains(where: { later.contains($0.id) })
      else { return nil }
      return section
    }
  }
  static func home(_ root: JSON) -> [HomeShelf] {
    var shelves: [HomeShelf] = []
    let sections = root["contents"]?["singleColumnBrowseResultsRenderer"]?["tabs"]?.array?.first?[
      "tabRenderer"]?["content"]?["sectionListRenderer"]?["contents"]?.array
    let renderers =
      sections.map { sections in
        sections.compactMap { $0["musicCarouselShelfRenderer"] ?? $0["musicShelfRenderer"] ?? $0["gridRenderer"] }
      }
      ?? (root.values(named: "musicCarouselShelfRenderer")
        + root.values(named: "musicShelfRenderer"))
    for renderer in renderers {
      let header = renderer["header"]?["musicCarouselShelfBasicHeaderRenderer"]
      let title = header?["title"]?.text() ?? renderer["header"]?["gridHeaderRenderer"]?["title"]?.text() ?? renderer["title"]?.text() ?? "Music"
      if title.range(of: #"\bvideos?\b"#, options: [.regularExpression, .caseInsensitive]) != nil {
        continue
      }
      let subtitle = header?["strapline"]?.text() ?? ""
      let contents = renderer["contents"]?.array ?? renderer["items"]?.array ?? []
      let items = contents.compactMap(shelfItem)
      if !items.isEmpty {
        let link = header?["title"]?["runs"]?.array?.compactMap {
          $0["navigationEndpoint"]?["browseEndpoint"]
        }.first
          ?? header?["moreContentButton"]?["buttonRenderer"]?["navigationEndpoint"]?["browseEndpoint"]
          ?? header?["moreContentButton"]?["musicMoreContentButtonRenderer"]?["navigationEndpoint"]?["browseEndpoint"]
          ?? header?["endIcons"]?.array?.compactMap {
            $0["musicNavigationButtonRenderer"]?["clickCommand"]?["browseEndpoint"]
              ?? $0["musicNavigationButtonRenderer"]?["navigationEndpoint"]?["browseEndpoint"]
          }.first
          ?? header?["navigationEndpoint"]?["browseEndpoint"]
        let endpoint = link?["browseId"]?.string.flatMap { id in
          id.isEmpty ? nil : BrowseEndpoint(id: id, params: link?["params"]?.string)
        }
        shelves.append(.init(title: title, subtitle: subtitle, items: unique(items), moreEndpoint: endpoint))
      }
    }
    return dedupeShelves(shelves)
  }

  static func podcastChip(_ root: JSON) -> BrowseEndpoint? {
    for chip in root.values(named: "chipCloudChipRenderer") {
      guard chip["text"]?.text()?.lowercased().contains("podcast") == true,
        let endpoint = chip["navigationEndpoint"]?["browseEndpoint"],
        let id = endpoint["browseId"]?.string
      else { continue }
      return BrowseEndpoint(id: id, params: endpoint["params"]?.string)
    }
    return nil
  }

  static func podcastShows(_ root: JSON) -> [ShelfItem] {
    unique(root.values(named: "musicResponsiveListItemRenderer").compactMap(shelfItem))
  }

  private static func episodes(_ root: JSON, show: String, showID: String) -> [Song] {
    var seen = Set<String>()
    return root.values(named: "musicMultiRowListItemRenderer").compactMap { row -> Song? in
      guard let id = row["onTap"]?["watchEndpoint"]?["videoId"]?.string,
        let title = row["title"]?.text(), !title.isEmpty, seen.insert(id).inserted
      else { return nil }
      return Song(videoId: id, title: title, artist: show, thumbnailURL: thumbnail(row),
        artistBrowseId: showID)
    }
  }

  static func catalogueShelf(_ root: JSON) -> CatalogueShelfPage {
    let envelope = root["continuationContents"] ?? root
    let scope = envelope["gridContinuation"] ?? envelope["musicShelfContinuation"]
      ?? root.values(named: "gridRenderer").first
      ?? root.values(named: "musicShelfRenderer").first
      ?? root.values(named: "appendContinuationItemsAction").first
      ?? root
    let entries = scope["items"]?.array ?? scope["contents"]?.array
      ?? scope["continuationItems"]?.array ?? []
    return CatalogueShelfPage(items: unique(entries.compactMap(shelfItem)), continuation: continuation(scope))
  }

  static func search(_ root: JSON, filter: SearchFilter) -> [SearchResult] {
    let cards = filter == .videos ? [] : root.values(named: "musicCardShelfRenderer")
    let promoted = cards.compactMap { card -> JSON? in
      if card["onTap"]?["watchEndpoint"]?["videoId"]?.string != nil { return card }
      guard let endpoint = card["onTap"]?["browseEndpoint"], var object = card.object else {
        return nil
      }
      object["navigationEndpoint"] = .object(["browseEndpoint": endpoint])
      return .object(object)
    }
    var creditedCardSongs: [String: Song] = [:]
    for card in cards {
      guard let endpoint = card["onTap"]?["browseEndpoint"],
        endpointKind(endpoint).contains("ARTIST"), let artist = card["title"]?.text()
      else { continue }
      for row in card.values(named: "musicResponsiveListItemRenderer") {
        if let track = song(
          row, fallbackArtist: artist, fallbackArtistId: endpoint["browseId"]?.string)
        {
          creditedCardSongs[track.id] = track
        }
      }
    }
    let renderers =
      promoted + root.values(named: "musicResponsiveListItemRenderer")
      + root.values(named: "musicTwoRowItemRenderer")
    var output: [SearchResult] = []
    for renderer in renderers {


      if let item = browse(renderer, expected: filter) {
        output.append(.browse(item))
      } else if let parsedSong = song(renderer),
        parsedSong.isMusicVideo == (filter == .videos)
      {
        let song = creditedCardSongs[parsedSong.id] ?? parsedSong
        output.append(
          filter == .all && renderer["onTap"]?["watchEndpoint"] != nil
            ? .topSong(song) : .song(song))
      }
    }
    var seen = Set<String>()
    return ExplicitEditionPolicy.order(output.filter { seen.insert($0.id).inserted })
  }

  static func accountPlaylists(_ root: JSON) -> [AccountPlaylist] {
    let nodes =
      root.values(named: "musicTwoRowItemRenderer")
      + root.values(named: "musicResponsiveListItemRenderer")
    var seen = Set<String>()
    return nodes.compactMap { node in
      guard let item = shelfItem(node), let browseID = item.browseId,
        browseID.hasPrefix("VL"),
        !["LM", "SE", "RD", "OLAK", "MPRE"].contains(where: { browseID.hasPrefix("VL" + $0) }),
        seen.insert(browseID).inserted
      else { return nil }
      return AccountPlaylist(
        id: String(browseID.dropFirst(2)), title: item.title,
        subtitle: item.subtitle, thumbnailURL: item.thumbnailURL)
    }
  }

  static func playlistOwned(_ root: JSON) -> Bool? {
    if !root.values(named: "musicEditablePlaylistDetailHeaderRenderer").isEmpty { return true }
    guard let header = root.values(named: "musicResponsiveHeaderRenderer").first else { return nil }
    if header.values(named: "menuNavigationItemRenderer").contains(where: {
      ["DELETE", "EDIT"].contains($0["icon"]?["iconType"]?.string ?? "")
    }) {
      return true
    }
    return !(header["buttons"]?.array ?? []).contains { button in
      guard let toggle = button["toggleButtonRenderer"] else { return false }
      return toggle["defaultIcon"]?["iconType"]?.string == "BOOKMARK_BORDER"
        || toggle["toggledIcon"]?["iconType"]?.string == "BOOKMARK"
    }
  }
  private static func detailHeader(_ root: JSON) -> JSON? {
    root.values(named: "musicResponsiveHeaderRenderer").first
      ?? root.values(named: "musicDetailHeaderRenderer").first ?? root.values(
        named: "musicImmersiveHeaderRenderer"
      ).first ?? root.values(named: "musicVisualHeaderRenderer").first
      ?? root.values(named: "musicHeaderRenderer").first
  }

  static func albumPlaylistBrowseID(_ root: JSON) -> String? {
    let header = detailHeader(root)
    let buttons = (header?.values(named: "musicPlayButtonRenderer") ?? [])
      + (header?.values(named: "buttonRenderer") ?? [])
    let canonical = root["microformat"]?["microformatDataRenderer"]?["urlCanonical"]?.string
      .flatMap { URLComponents(string: $0)?.queryItems?.first { $0.name == "list" }?.value }
    let candidates = buttons.compactMap { button in
      let endpoint = button["playNavigationEndpoint"] ?? button["navigationEndpoint"] ?? button
      return endpoint["watchPlaylistEndpoint"]?["playlistId"]?.string
        ?? endpoint["watchEndpoint"]?["playlistId"]?.string
    } + [canonical].compactMap { $0 }
    return candidates.compactMap { id -> String? in
      let playlistID = id.hasPrefix("VL") ? String(id.dropFirst(2)) : id
      guard playlistID.hasPrefix("OLAK5uy_"), playlistID.count > "OLAK5uy_".count else { return nil }
      return "VL" + playlistID
    }.first
  }

  static func detail(_ root: JSON, browseId: String) -> DetailPage {
    let header = detailHeader(root)
    let title = header?["title"]?.text() ?? root.firstString(named: "title") ?? "Music"
    var seenHeaderLines = Set<String>()
    let subtitle = [header?["straplineTextOne"]?.text(), header?["subtitle"]?.text()]
      .compactMap { $0 }.filter { !$0.isEmpty && seenHeaderLines.insert($0).inserted }
      .joined(separator: " • ")
    let art = thumbnail(header ?? root)
    let headerArtist =
      header.flatMap { linkedText($0, pageKind: "ARTIST") }
      ?? artistFromSubtitle(subtitle)
    let headerArtistId = header?.values(named: "browseEndpoint").first {
      endpointKind($0).contains("ARTIST")
    }?["browseId"]?.string
    let lower = browseId.lowercased()
    let albumPage = lower.hasPrefix("mpre")
    let artistShelf = lower.hasPrefix("uc") ? root.values(named: "musicShelfRenderer").first {
      !$0.values(named: "musicResponsiveListItemRenderer").isEmpty
    } : nil
    let artistSongsLink = artistShelf?["title"]?["runs"]?.array?.compactMap {
      $0["navigationEndpoint"]?["browseEndpoint"]
    }.first ?? artistShelf?["bottomEndpoint"]?["browseEndpoint"]
    let artistSongsEndpoint = artistSongsLink?["browseId"]?.string.flatMap { id in
      id.isEmpty ? nil : BrowseEndpoint(id: id, params: artistSongsLink?["params"]?.string)
    }
    let playlistShelf = root.values(named: "musicPlaylistShelfRenderer").first
    let songScope = playlistShelf ?? artistShelf ?? root
    let songs = uniqueSongs(
      songScope.values(named: "musicResponsiveListItemRenderer").compactMap {
        song(
          $0, fallbackArtist: artistShelf == nil ? headerArtist : title,
          fallbackArtistId: artistShelf == nil ? headerArtistId : browseId,
          fallbackAlbumName: albumPage ? title : nil,
          fallbackAlbumId: albumPage ? browseId : nil)
      }, preservingPlaylistEntries: lower.hasPrefix("vl") || lower.hasPrefix("pl")
    ).map { song in
      var track = song


      if albumPage && track.thumbnailURL == nil { track.thumbnailURL = art }


      if lower.hasPrefix("vl") || lower.hasPrefix("pl") { track.allowsOriginalVideoPlayback = true }
      return track
    }
    let listed = songs.isEmpty ? episodes(root, show: title, showID: browseId) : songs
    let sections = home(root).filter { !$0.items.isEmpty }
    let kind: BrowseKind =
      lower.hasPrefix("mpre")
      ? .album
      : lower.hasPrefix("uc")
        ? .artist : lower.hasPrefix("vl") || lower.hasPrefix("pl") ? .playlist : .other
    return .init(
      browseId: browseId, title: title, subtitle: subtitle, thumbnailURL: art, kind: kind,
      songs: listed, sections: sections,
      description: header?.values(named: "description").compactMap { $0.text() }.first,
      continuation: continuation(songScope),
      playlistOwned: kind == .playlist ? playlistOwned(root) : nil,
      artistSongsEndpoint: artistSongsEndpoint)
  }

  static func detailContinuation(_ root: JSON, page: DetailPage) -> (songs: [Song], token: String?)
  {
    let envelope = root["continuationContents"] ?? root
    let appendedPlaylist = page.kind == .playlist
      ? root["onResponseReceivedActions"]?.array?.lazy.compactMap { $0["appendContinuationItemsAction"] }.first
      : nil
    let scope = envelope["musicPlaylistShelfContinuation"]
      ?? appendedPlaylist ?? envelope["musicShelfContinuation"] ?? envelope
    let songs = uniqueSongs(
      scope.values(named: "musicResponsiveListItemRenderer").compactMap {
        song(
          $0, fallbackArtist: page.kind == .album ? page.songs.first?.artist : nil,
          fallbackArtistId: page.kind == .album ? page.songs.first?.artistBrowseId : nil,
          fallbackAlbumName: page.kind == .album ? page.title : nil,
          fallbackAlbumId: page.kind == .album ? page.browseId : nil)
      }, preservingPlaylistEntries: page.kind == .playlist
    ).map { song in
      var track = song
      if page.kind == .album && track.thumbnailURL == nil {
        track.thumbnailURL = page.thumbnailURL
      }
      if page.kind == .album {
        track.albumName = page.title
        track.albumBrowseId = page.browseId
      }
      if page.kind == .playlist { track.allowsOriginalVideoPlayback = true }
      return track
    }
    return (songs, continuation(scope))
  }

  static func continuation(_ root: JSON) -> String? {
    root.values(named: "continuationCommand").compactMap { $0["token"]?.string }.first
      ?? root.values(named: "nextContinuationData").compactMap { $0["continuation"]?.string }.first
  }

  static func suggestions(_ root: JSON) -> [String] {
    var seen = Set<String>()
    return root.values(named: "query").compactMap(\.string).filter {
      !$0.isEmpty && seen.insert($0).inserted
    }
  }

  static func songsDeep(_ root: JSON) -> [Song] {
    uniqueSongs(
      root.values(named: "musicResponsiveListItemRenderer").compactMap { song($0) }
        + root.values(named: "musicTwoRowItemRenderer").compactMap { song($0) })
  }


  static func watchQueue(_ root: JSON) -> [Song] {
    uniqueSongs(
      root.values(named: "playlistPanelVideoRenderer").compactMap { row in
        guard let id = row["videoId"]?.string?.nonEmpty,
          let title = row["title"]?.text()?.nonEmpty
        else { return nil }
        let byline = row["longBylineText"] ?? .object([:])
        let runs = byline["runs"]?.array ?? []
        let texts = runs.compactMap { $0["text"]?.string }
        let artist = texts.prefix(while: { !$0.contains("•") }).joined().trimmingCharacters(
          in: .whitespacesAndNewlines)
        let endpoints = byline.values(named: "browseEndpoint")
        let album = endpoints.first { endpointKind($0).contains("ALBUM") }
        let credit = endpoints.first { endpointKind($0).contains("ARTIST") }
        return Song(
          videoId: id, title: title, artist: artist,
          thumbnailURL: thumbnail(row), durationText: row["lengthText"]?.text()?.nonEmpty,
          albumName: linkedText(byline, pageKind: "ALBUM"),
          albumBrowseId: album?["browseId"]?.string,
          artistBrowseId: credit?["browseId"]?.string,
          videoThumbnail: texts.contains { $0.localizedCaseInsensitiveContains("views") }
            || isVideoThumbnail(row), isExplicit: explicitBadge(row), musicVideoType: musicVideoType(row))
      })
  }

  private static func song(
    _ renderer: JSON, fallbackArtist: String? = nil, fallbackArtistId: String? = nil,
    fallbackAlbumName: String? = nil, fallbackAlbumId: String? = nil
  ) -> Song? {
    let videoId =
      renderer["onTap"]?["watchEndpoint"]?["videoId"]?.string
      ?? renderer["playlistItemData"]?["videoId"]?.string
      ?? renderer["overlay"]?["musicItemThumbnailOverlayRenderer"]?["content"]?[
        "musicPlayButtonRenderer"]?["playNavigationEndpoint"]?["watchEndpoint"]?["videoId"]?.string
      ?? renderer["navigationEndpoint"]?["watchEndpoint"]?["videoId"]?.string
      ?? renderer.values(named: "watchEndpoint").compactMap { $0["videoId"]?.string }.first
      ?? renderer.firstString(named: "videoId")
    guard let videoId, !videoId.isEmpty else { return nil }
    let columns =
      renderer["flexColumns"]?.array?.compactMap {
        $0["musicResponsiveListItemFlexColumnRenderer"]?["text"]?.text()
      } ?? []
    guard let title = (columns.first ?? renderer["title"]?.text())?.nonEmpty else { return nil }
    let metadata = Array(columns.dropFirst()) + [renderer["subtitle"]?.text()].compactMap { $0 }
    let fixed =
      renderer["fixedColumns"]?.array?.compactMap {
        $0["musicResponsiveListItemFixedColumnRenderer"]?["text"]?.text()
      } ?? []
    let duration = (fixed + metadata).flatMap { $0.components(separatedBy: " • ") }.map {
      $0.trimmingCharacters(in: .whitespacesAndNewlines)
    }.first {
      $0.range(of: #"^\d{1,2}:\d{2}(:\d{2})?$"#, options: .regularExpression) != nil
    }
    let columnRuns = (renderer["flexColumns"]?.array ?? []).flatMap {
      $0["musicResponsiveListItemFlexColumnRenderer"]?["text"]?["runs"]?.array ?? []
    }
    let subtitleRuns =
      renderer["flexColumns"]?.array?.dropFirst().first?[
        "musicResponsiveListItemFlexColumnRenderer"]?["text"]?["runs"]?.array
      ?? renderer["subtitle"]?["runs"]?.array ?? []
    let creditRoot = JSON.object(["runs": .array(columnRuns.isEmpty ? subtitleRuns : columnRuns)])
    let browseEndpoints = creditRoot.values(named: "browseEndpoint")
    let album = browseEndpoints.first { endpointKind($0).contains("ALBUM") }
    let artist = browseEndpoints.first { endpointKind($0).contains("ARTIST") }
    let albumName = linkedText(creditRoot, pageKind: "ALBUM")
    let parts = metadata.flatMap { $0.components(separatedBy: " • ") }.map {
      $0.trimmingCharacters(in: .whitespaces)
    }.filter { !$0.isEmpty }
    let typeWords: Set<String> = ["song", "video", "single", "album", "ep", "playlist"]
    let parsedArtist = parts.first {
      !typeWords.contains($0.lowercased())
        && $0 != albumName
        && $0.range(of: #"^\d{1,2}:\d{2}(:\d{2})?$"#, options: .regularExpression) == nil
        && !isSubtitleCounter($0)
    }
    let artistName =
      artistNamesFromRuns(subtitleRuns)
      ?? linkedText(creditRoot, pageKind: "ARTIST") ?? parsedArtist ?? fallbackArtist
    return Song(
      videoId: videoId, title: title,
      artist: artistName ?? "Artist unavailable", thumbnailURL: thumbnail(renderer),
      durationText: duration,
      albumName: albumName ?? fallbackAlbumName,
      albumBrowseId: album?["browseId"]?.string ?? fallbackAlbumId,
      artistBrowseId: artist?["browseId"]?.string ?? fallbackArtistId, localFile: nil,
      videoThumbnail: isVideoThumbnail(renderer), isExplicit: explicitBadge(renderer),
      musicVideoType: musicVideoType(renderer),
      playlistEntryID: renderer["playlistItemData"]?["playlistSetVideoId"]?.string
        ?? renderer["playlistItemData"]?["setVideoId"]?.string
        ?? renderer.values(named: "playlistEditEndpoint").flatMap { $0["actions"]?.array ?? [] }
          .first(where: { $0["removedVideoId"]?.string == videoId })?["setVideoId"]?.string)
  }



  static func artistFromSubtitle(_ subtitle: String) -> String? {
    let ignored: Set<String> = ["song", "video", "single", "album", "ep", "playlist"]
    return subtitle.components(separatedBy: " • ").map {
      $0.trimmingCharacters(in: .whitespacesAndNewlines)
    }.first {
      !$0.isEmpty && !ignored.contains($0.lowercased())
        && $0.range(of: #"^\d{1,2}:\d{2}(:\d{2})?$"#, options: .regularExpression) == nil
        && !isSubtitleCounter($0)
    }
  }

  private static func isSubtitleCounter(_ value: String) -> Bool {
    value.range(of: #"^[\d,.\s\u00a0\u202f]+[KMB]?\s*(plays?|views?|songs?|subscribers?|likes?|lectures?|vues?|titres?|morceaux?|abonn[eé]s?|reproducciones|visualiza[çc][oõ]es|aufrufe)$"#,
      options: [.regularExpression, .caseInsensitive]) != nil
  }

  private static func shelfItem(_ value: JSON) -> ShelfItem? {
    let renderer =
      value["musicTwoRowItemRenderer"] ?? value["musicResponsiveListItemRenderer"] ?? value
    let title =
      renderer["title"]?.text()
      ?? renderer.values(named: "flexColumn").compactMap { $0.firstString(named: "text") }.first
    guard let title, !title.isEmpty else { return nil }
    let subtitle =
      renderer["subtitle"]?.text() ?? renderer.values(named: "flexColumn").compactMap {
        $0.firstString(named: "text")
      }.dropFirst().first ?? ""


    let navigation = renderer["navigationEndpoint"]
    let browse = navigation?["browseEndpoint"]?["browseId"]?.string
    let video =
      browse == nil
      ? (navigation?["watchEndpoint"]?["videoId"]?.string
        ?? renderer.values(named: "watchEndpoint").compactMap { $0["videoId"]?.string }.first)
      : nil
    guard video != nil || browse != nil else { return nil }
    if browse == nil, video != nil, isVideoThumbnail(renderer) { return nil }
    return .init(
      id: video ?? browse!, title: title, subtitle: subtitle, thumbnailURL: thumbnail(renderer),
      videoId: video, browseId: browse, isExplicit: explicitBadge(renderer))
  }

  private static func browse(_ renderer: JSON, expected: SearchFilter) -> BrowseItem? {
    guard let endpoint = renderer["navigationEndpoint"]?["browseEndpoint"],
      let id = endpoint["browseId"]?.string
    else { return nil }
    let columns =
      renderer["flexColumns"]?.array?.compactMap {
        $0["musicResponsiveListItemFlexColumnRenderer"]?["text"]?.text()
      } ?? []
    let title = renderer["title"]?.text() ?? columns.first ?? "Music"
    let subtitle = renderer["subtitle"]?.text() ?? columns.dropFirst().first ?? ""
    let pageType =
      endpoint["browseEndpointContextSupportedConfigs"]?[
        "browseEndpointContextMusicConfig"]?["pageType"]?.string ?? ""
    let kind: BrowseKind =
      pageType.contains("ARTIST") || id.hasPrefix("UC") || expected == .artists
      ? .artist
      : pageType.contains("ALBUM") || id.hasPrefix("MPRE") || expected == .albums
        ? .album
        : pageType.contains("PLAYLIST") || id.hasPrefix("VL") || expected == .playlists
          ? .playlist : .other
    return .init(
      browseId: id, title: title, subtitle: subtitle, thumbnailURL: thumbnail(renderer), kind: kind)
  }

  private static func artworkThumbnails(_ root: JSON) -> [JSON] {
    let branch =
      root["thumbnailRenderer"] ?? root["thumbnail"]
      ?? root["foregroundThumbnail"] ?? root


    if let music = branch["musicThumbnailRenderer"] {
      return music["thumbnail"]?["thumbnails"]?.array ?? []
    }
    if let direct = branch["thumbnails"]?.array { return direct }
    return branch.values(named: "musicThumbnailRenderer").first?["thumbnail"]?["thumbnails"]?.array
      ?? []
  }
  private static func isVideoThumbnail(_ root: JSON) -> Bool {
    if let type = musicVideoType(root) {
      if type == "MUSIC_VIDEO_TYPE_ATV" { return false }
      if type == "MUSIC_VIDEO_TYPE_OMV" { return true }
    }
    guard let last = artworkThumbnails(root).last,
      let width = last["width"]?.numberValue, let height = last["height"]?.numberValue,
      width > 0, height > 0
    else { return false }
    return !(0.85...1.15).contains(width / height)
  }
  private static func musicVideoType(_ root: JSON) -> String? {
    if let direct = root["musicVideoType"]?.string { return direct }
    let primary = root["onTap"]?["watchEndpoint"]
      ?? root["navigationEndpoint"]?["watchEndpoint"]
      ?? root["overlay"]?["musicItemThumbnailOverlayRenderer"]?["content"]?[
        "musicPlayButtonRenderer"]?["playNavigationEndpoint"]?["watchEndpoint"]
    let id = root["videoId"]?.string ?? root["playlistItemData"]?["videoId"]?.string
      ?? primary?["videoId"]?.string
    func type(_ endpoint: JSON) -> String? {
      endpoint["watchEndpointMusicSupportedConfigs"]?["watchEndpointMusicConfig"]?["musicVideoType"]?.string
    }
    if let primary, let value = type(primary) { return value }
    guard let id else { return nil }
    return root.values(named: "watchEndpoint").first { $0["videoId"]?.string == id && type($0) != nil }.flatMap(type)
  }
  private static func thumbnail(_ root: JSON) -> URL? {

    guard let raw = artworkThumbnails(root).last?["url"]?.string else { return nil }
    return URL(string: raw.hasPrefix("//") ? "https:" + raw : raw)
  }
  private static func explicitBadge(_ root: JSON) -> Bool? {
    func contains(_ value: JSON) -> Bool {
      if value.string == "MUSIC_EXPLICIT_BADGE" { return true }
      if let array = value.array { return array.contains(where: contains) }
      return value.object?.values.contains(where: contains) == true
    }
    return contains(root) ? true : nil
  }
  private static func endpointKind(_ endpoint: JSON) -> String {
    endpoint["browseEndpointContextSupportedConfigs"]?["browseEndpointContextMusicConfig"]?[
      "pageType"]?.string ?? ""
  }
  static func artistNamesFromRuns(_ runs: [JSON]) -> String? {
    var groups: [[JSON]] = [[]]
    for run in runs {
      if run["text"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines) == "•" {
        groups.append([])
      } else {
        groups[groups.count - 1].append(run)
      }
    }
    guard
      let group = groups.first(where: { group in
        group.contains { run in
          guard let endpoint = run["navigationEndpoint"]?["browseEndpoint"] else { return false }
          return endpointKind(endpoint).contains("ARTIST")
        }
      })
    else { return nil }
    var seen = Set<String>()
    let names = group.enumerated().compactMap { index, run -> String? in
      guard index % 2 == 0,
        let text = run["text"]?.string?
          .trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty,
        seen.insert(text).inserted
      else { return nil }
      return text
    }
    return names.isEmpty ? nil : names.joined(separator: ", ")
  }
  private static func linkedText(_ root: JSON, pageKind: String) -> String? {
    for run in root.values(named: "runs").flatMap({ $0.array ?? [] }) {
      guard let endpoint = run["navigationEndpoint"]?["browseEndpoint"],
        endpointKind(endpoint).contains(pageKind), let text = run["text"]?.string?.nonEmpty
      else { continue }
      return text
    }
    return nil
  }
  private static func unique(_ items: [ShelfItem]) -> [ShelfItem] {
    var seen = Set<String>()
    return items.filter { seen.insert($0.id).inserted }
  }
  private static func uniqueSongs(_ songs: [Song], preservingPlaylistEntries: Bool = false) -> [Song] {
    var seen = Set<String>()
    return songs.filter {
      seen.insert(preservingPlaylistEntries ? $0.playlistEntryID ?? $0.videoId : $0.videoId).inserted
    }
  }
  private static func dedupeShelves(_ shelves: [HomeShelf]) -> [HomeShelf] {
    var seen = Set<String>()
    return shelves.filter { seen.insert($0.title.lowercased()).inserted }
  }
}

extension String {
  fileprivate var nonEmpty: String? { isEmpty ? nil : self }
}
