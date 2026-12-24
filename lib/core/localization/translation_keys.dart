/// String constants for every translatable UI label. Each key must have an
/// entry in BOTH `lang/en_us.dart` and `lang/ar_ar.dart`.
class TranslationKeys {
  TranslationKeys._();

  // App
  static const appName = 'app_name';

  // Common actions
  static const retry = 'retry';
  static const cancel = 'cancel';
  static const create = 'create';
  static const delete = 'delete';
  static const close = 'close';
  static const save = 'save';
  static const ok = 'ok';

  // Exit-app confirmation (Android back at the home shell)
  static const exitAppTitle = 'exit_app_title';
  static const exitAppMessage = 'exit_app_message';
  static const exitApp = 'exit_app';

  // Network / failure keys (must match DioApiClient + repository mappings)
  static const errorTimeout = 'error_timeout';
  static const errorNoInternet = 'error_no_internet';
  static const errorServer = 'error_server';
  static const errorRequestFailed = 'error_request_failed';
  static const errorNotFound = 'error_not_found';
  static const errorUnknown = 'error_unknown';

  // Torrent failure keys (must match torrent_streamer.ts error keys)
  static const torrentInvalidMagnet = 'torrent_invalid_magnet';
  static const torrentTimeout = 'torrent_timeout';
  static const torrentNoVideo = 'torrent_no_video';
  static const torrentFailed = 'torrent_failed';

  // Rooms list
  static const roomsTitle = 'rooms_title';
  static const roomsSubtitle = 'rooms_subtitle';
  static const roomsEmpty = 'rooms_empty';
  static const roomsEmptyHint = 'rooms_empty_hint';
  static const watching = 'watching'; // "<n> watching"
  static const noOneWatching = 'no_one_watching';
  static const passwordProtected = 'password_protected';
  static const externalBadge = 'external_badge';
  static const createRoom = 'create_room';

  // Discovery (search / filters / favorites)
  static const searchRooms = 'search_rooms';
  static const roomsNoResults = 'rooms_no_results';
  static const favorites = 'favorites';
  static const recent = 'recent';
  static const categoryAll = 'category_all';

  // Bottom navigation tabs
  static const roomsTab = 'rooms_tab';
  static const cinemaTab = 'cinema_tab';
  static const browseTab = 'browse_tab';
  static const favoritesTab = 'favorites_tab';
  static const youtubeTab = 'youtube_tab';
  static const tvTab = 'tv_tab';

  // Live TV (isolated YacineTV catalogue → on-device native player)
  static const tvTitle = 'tv_title';
  static const tvChannels = 'tv_channels';
  static const tvEmpty = 'tv_empty';
  static const tvLive = 'tv_live';
  static const tvChannelUnavailable = 'tv_channel_unavailable';
  static const tvCreateRoom = 'tv_create_room';
  static const tvPreviewFailed = 'tv_preview_failed';

  // Cinema (isolated EgyBest catalogue → on-device resolve → direct-download room)
  static const cinemaTitle = 'cinema_title';
  static const cinemaSearchHint = 'cinema_search_hint';
  static const cinemaNoResults = 'cinema_no_results';
  static const cinemaNoResultsHint = 'cinema_no_results_hint';
  static const cinemaChooseServer = 'cinema_choose_server';
  static const cinemaNoServers = 'cinema_no_servers';
  static const cinemaResolveFailed = 'cinema_resolve_failed';
  static const cinemaDirectFile = 'cinema_direct_file';
  static const cinemaStreamHost = 'cinema_stream_host';
  static const cinemaLoading = 'cinema_loading';
  static const cinemaUnavailable = 'cinema_unavailable';
  static const cinemaNoEpisodes = 'cinema_no_episodes';
  static const favoritesSourceImdb = 'favorites_source_imdb';
  static const favoritesSourceCinema = 'favorites_source_cinema';

  // YouTube search tab (isolated "search → server download" feature)
  static const youtubeSearchHint = 'youtube_search_hint';
  static const youtubeSearchPrompt = 'youtube_search_prompt';
  static const youtubeNoResults = 'youtube_no_results';
  static const youtubeUnavailable = 'youtube_unavailable';
  static const youtubeCreateRoom = 'youtube_create_room';

  // Favorites (saved movies/series)
  static const favoritesTitle = 'favorites_title';
  static const favoritesEmpty = 'favorites_empty';
  static const favoritesEmptyHint = 'favorites_empty_hint';

  // IMDb ratings dashboard (season/episode ratings on the detail page)
  static const imdbEpisodesTitle = 'imdb_episodes_title';
  static const imdbNotRated = 'imdb_not_rated';
  static const episodeWatch = 'episode_watch';
  static const episodeAdd = 'episode_add';
  static const episodeGetHow = 'episode_get_how';
  static const episodeMinutes = 'episode_minutes';
  static const episodeNotAired = 'episode_not_aired';
  static const imdbNoEpisodes = 'imdb_no_episodes';
  static const imdbCastTitle = 'imdb_cast_title';
  static const imdbSimilarTitle = 'imdb_similar_title';
  static const imdbTitlesWith = 'imdb_titles_with';
  static const imdbNamesAnd = 'imdb_names_and';
  static const imdbClearFilter = 'imdb_clear_filter';
  static const imdbNoTitlesFound = 'imdb_no_titles_found';

  // TopCinema (isolated direct-download "second way")
  static const topcinemaButton = 'topcinema_button';
  static const topcinemaChooseSource = 'topcinema_choose_source';
  static const topcinemaDirectLink = 'topcinema_direct_link';
  static const topcinemaTitle = 'topcinema_title';
  static const topcinemaNameHint = 'topcinema_name_hint';
  static const topcinemaGo = 'topcinema_go';
  static const topcinemaNotFound = 'topcinema_not_found';
  static const topcinemaUnavailable = 'topcinema_unavailable';


  // Browse (catalogue)
  static const browseTitle = 'browse_title';
  static const browserTitle = 'browser_title';
  static const browserHint = 'browser_hint';
  static const browserBack = 'browser_back';
  static const browserForward = 'browser_forward';
  static const browserReload = 'browser_reload';
  static const browserNotConfigured = 'browser_not_configured';
  static const browserVideoCopied = 'browser_video_copied';
  static const browserCopyLink = 'browser_copy_link';
  static const browserCreateRoom = 'browser_create_room';
  static const browserOpenLink = 'browser_open_link';
  static const browserSavedSites = 'browser_saved_sites';
  static const browserSaveSite = 'browser_save_site';
  static const browserRemoveSaved = 'browser_remove_saved';
  static const browserNoSaved = 'browser_no_saved';
  static const browserLinks = 'browser_links';
  static const browserLinksFilter = 'browser_links_filter';
  static const browserLinksEmpty = 'browser_links_empty';
  static const browseSearchHint = 'browse_search_hint';
  static const browseAskMoby = 'browse_ask_moby';
  static const browseMobyHint = 'browse_moby_hint';
  static const aiNotSetUp = 'ai_not_set_up';
  // Moby in the room: auto next episode, remembered quality, call button
  static const mobyCall = 'moby_call';
  static const mobyDownloadingNext = 'moby_downloading_next';
  static const mobyQualitySaved = 'moby_quality_saved';
  static const mobyQualityOff = 'moby_quality_off';
  static const mobyQualityNotSeries = 'moby_quality_not_series';
  static const autoNextIn = 'auto_next_in';
  static const roomEpisodeExists = 'room_episode_exists';
  static const aiBusy = 'ai_busy';
  static const aiFailed = 'ai_failed';
  static const allGenres = 'all_genres';
  static const browseNoResults = 'browse_no_results';
  static const browseNoResultsHint = 'browse_no_results_hint';
  static const loadMore = 'load_more';
  static const browseSort = 'browse_sort';
  static const browseSortDefault = 'browse_sort_default';
  static const browseSortRelease = 'browse_sort_release';
  static const browseSortRating = 'browse_sort_rating';
  static const browseSortAscending = 'browse_sort_ascending';
  static const browseSortDescending = 'browse_sort_descending';
  static const torrentSearching = 'torrent_searching';
  static const torrentNotAvailable = 'torrent_not_available';

  // Source picker (episodes for series, qualities for movies)
  static const chooseEpisode = 'choose_episode';
  static const chooseSeason = 'choose_season';
  static const chooseQuality = 'choose_quality';
  static const season = 'season';
  static const fullSeason = 'full_season';
  static const collectionsPacks = 'collections_packs';
  static const otherSources = 'other_sources';

  // Categories
  static const category = 'category';
  static const categoryMovies = 'category_movies';
  static const categorySeries = 'category_series';
  static const categoryAnime = 'category_anime';
  static const categorySports = 'category_sports';
  static const categoryMusic = 'category_music';
  static const categoryGaming = 'category_gaming';
  static const categoryNews = 'category_news';
  static const categoryOther = 'category_other';

  // Share / invite
  static const share = 'share';
  static const shareRoom = 'share_room';
  static const copyLink = 'copy_link';
  static const linkCopied = 'link_copied';
  static const copy = 'copy';
  static const copied = 'copied';
  static const scanToJoin = 'scan_to_join';

  // Room / watch screen
  static const live = 'live';
  static const connecting = 'connecting';
  static const reconnecting = 'reconnecting';
  static const disconnected = 'disconnected';
  static const videoUnavailable = 'video_unavailable';
  static const waitingForViewers = 'waiting_for_viewers'; // someone buffering
  static const youAreBuffering = 'you_are_buffering';
  static const resync = 'resync';
  static const changeSource = 'change_source';
  static const leaveRoom = 'leave_room';
  static const deleteRoom = 'delete_room';
  static const roomDeleted = 'room_deleted';
  static const deleteRoomConfirm = 'delete_room_confirm';
  static const roomNotEmpty = 'room_not_empty';
  static const playbackSpeed = 'playback_speed';
  static const fullscreen = 'fullscreen';
  static const pictureInPicture = 'picture_in_picture';
  static const viewersTab = 'viewers_tab';
  static const chatTab = 'chat_tab';

  // Chat
  static const chatHint = 'chat_hint';
  static const chatEmpty = 'chat_empty';
  static const chatThrottled = 'chat_throttled';
  static const chatSending = 'chat_sending';
  static const chatRetry = 'chat_retry';
  static const chatReceived = 'chat_received';
  static const messages = 'messages';
  static const writing = 'writing';

  // Voice messages
  static const voiceSlideToCancel = 'voice_slide_to_cancel';
  static const voiceReleaseToCancel = 'voice_release_to_cancel';
  static const voiceMicPermission = 'voice_mic_permission';
  static const voiceHoldToRecord = 'voice_hold_to_record';
  static const voiceMessage = 'voice_message';

  // Presence join/leave toasts ("<name> joined" / "<name> left")
  static const userJoined = 'user_joined';
  static const userLeft = 'user_left';

  // Drawing on video
  static const draw = 'draw';

  // Raise hand
  static const raiseHand = 'raise_hand';
  static const lowerHand = 'lower_hand';
  static const handRaised = 'hand_raised';
  static const handsUp = 'hands_up';

  // Reactions
  static const reactions = 'reactions';
  static const chooseReactions = 'choose_reactions';
  static const addEmoji = 'add_emoji';
  static const addEmojiHint = 'add_emoji_hint';

  // Voice (tap-to-talk)
  static const holdToTalk = 'hold_to_talk';
  static const tapToTalk = 'tap_to_talk';
  static const speaking = 'speaking';
  static const roomOptions = 'roomOptions';
  static const micPermissionDenied = 'mic_permission_denied';

  // Per-user touch lock (disables the video's tap layer; emoji/chat/mic stay on)
  static const lockControls = 'lock_controls';
  static const unlockControls = 'unlock_controls';

  // Subtitles
  static const addSubtitle = 'add_subtitle';
  static const subtitleAdded = 'subtitle_added';
  static const subtitleExternalOnly = 'subtitle_external_only';

  // Subtitle display settings (shared across the room)
  static const subtitleSettings = 'subtitle_settings';
  static const subtitleTiming = 'subtitle_timing';
  static const subtitleTimingHint = 'subtitle_timing_hint';
  static const directSearchOnServer = 'direct_search_on_server';
  static const subtitleShow = 'subtitle_show';
  static const subtitleHide = 'subtitle_hide';
  static const subtitleThisDevice = 'subtitle_this_device';
  static const subtitleBackground = 'subtitle_background';
  static const subtitleBgNone = 'subtitle_bg_none';
  static const subtitleBgDim = 'subtitle_bg_dim';
  static const subtitleBgSolid = 'subtitle_bg_solid';
  static const subtitleEarlier = 'subtitle_earlier';
  static const subtitleLater = 'subtitle_later';
  static const subtitleInSync = 'subtitle_in_sync';
  static const subtitleThickness = 'subtitle_thickness';
  static const subtitleSize = 'subtitle_size';
  static const reset = 'reset';

  // Offline cache (videos downloaded to this device)
  static const cachedVideos = 'cached_videos';
  static const cachedVideosEmpty = 'cached_videos_empty';
  static const cachedVideosEmptyHint = 'cached_videos_empty_hint';
  static const downloadForOffline = 'download_for_offline';
  static const savedOffline = 'saved_offline';
  static const downloadPaused = 'download_paused';
  static const downloadFailed = 'download_failed';
  static const pause = 'pause';
  static const resume = 'resume';
  static const deleteDownload = 'delete_download';
  static const deleteDownloadConfirm = 'delete_download_confirm';
  static const deleteAll = 'delete_all';
  static const deleteAllConfirm = 'delete_all_confirm';
  static const storageUsed = 'storage_used';

  // Server operations (transfers) panel
  static const operationsTitle = 'operations_title';
  static const operationsEmpty = 'operations_empty';
  static const operationsClearFinished = 'operations_clear_finished';
  static const operationDone = 'operation_done';
  static const operationCanceled = 'operation_canceled';
  static const operationKindDownload = 'operation_kind_download';
  static const operationKindTorrent = 'operation_kind_torrent';
  static const operationKindMagnet = 'operation_kind_magnet';
  static const operationKindUpload = 'operation_kind_upload';

  // Foreground service (ongoing notification for background transfers/downloads)
  static const fgChannelName = 'fg_channel_name';
  static const fgChannelDesc = 'fg_channel_desc';
  static const fgActiveTransfers = 'fg_active_transfers'; // suffix: "3 <this>"
  static const fgInRoom = 'fg_in_room';
  static const roomBatteryTitle = 'room_battery_title';
  static const roomBatteryBody = 'room_battery_body';
  static const roomBatteryAllow = 'room_battery_allow';

  // Online subtitles (OpenSubtitles search)
  static const downloadSubtitle = 'download_subtitle';
  static const subtitleLanguage = 'subtitle_language';
  static const subtitlesSearching = 'subtitles_searching';
  static const subtitlesNoResults = 'subtitles_no_results';
  static const subtitleImdbHint = 'subtitle_imdb_hint';
  static const subtitleSeasonHint = 'subtitle_season_hint';
  static const subtitleEpisodeHint = 'subtitle_episode_hint';
  static const subtitleApplyFailed = 'subtitle_apply_failed';

  // Create room
  static const createRoomTitle = 'create_room_title';
  static const roomName = 'room_name';
  static const roomNameHint = 'room_name_hint';
  static const sourceType = 'source_type';
  static const typeExternal = 'type_external';
  static const typeExternalDesc = 'type_external_desc';
  static const typeDownload = 'type_download';
  static const typeDownloadDesc = 'type_download_desc';
  static const typeUpload = 'type_upload';
  static const typeUploadDesc = 'type_upload_desc';
  static const typeTorrent = 'type_torrent';
  static const typeTorrentDesc = 'type_torrent_desc';
  static const typeYoutube = 'type_youtube';
  static const typeYoutubeDesc = 'type_youtube_desc';
  static const typeTelegram = 'type_telegram';
  static const typeTelegramDesc = 'type_telegram_desc';
  static const externalUrl = 'external_url';
  static const externalUrlHint = 'external_url_hint';
  static const videoUrl = 'video_url';
  static const videoUrlHint = 'video_url_hint';
  static const magnetUrl = 'magnet_url';
  static const magnetUrlHint = 'magnet_url_hint';
  static const youtubeLink = 'youtube_link';
  static const youtubeLinkHint = 'youtube_link_hint';
  static const telegramLink = 'telegram_link';
  static const telegramLinkHint = 'telegram_link_hint';
  static const pickVideo = 'pick_video';
  static const password = 'password';
  static const passwordOptionalHint = 'password_optional_hint';
  static const creatingRoom = 'creating_room';
  static const downloadingVideo = 'downloading_video';
  static const preparingTorrent = 'preparing_torrent';
  static const uploadingVideo = 'uploading_video';
  static const changeSourceUrlHint = 'change_source_url_hint';

  // Local ("play locally") rooms — the video stays on each viewer's device.
  static const typeLocal = 'type_local';
  static const typeLocalDesc = 'type_local_desc';
  static const localAlsoUpload = 'local_also_upload';
  static const localAlsoUploadDesc = 'local_also_upload_desc';
  static const preparingLocalCopy = 'preparing_local_copy';
  static const localRoomTitle = 'local_room_title';
  static const localRoomInstruction = 'local_room_instruction';
  static const chooseFile = 'choose_file';
  static const watchOnlineInstead = 'watch_online_instead';
  static const localRoomWebUnsupported = 'local_room_web_unsupported';
  static const preparingLocalFile = 'preparing_local_file';
  static const localFileError = 'local_file_error';
  static const syncOffset = 'sync_offset';
  static const resetOffset = 'reset_offset';
  static const replaceLocalFile = 'replace_local_file';

  // Unlock
  static const enterPassword = 'enter_password';
  static const unlock = 'unlock';
  static const incorrectPassword = 'incorrect_password';

  // Identity
  static const yourName = 'your_name';
  static const enterName = 'enter_name';
  static const anonymous = 'anonymous';

  // Settings
  static const settings = 'settings';
  static const theme = 'theme';
  static const language = 'language';
  static const server = 'server';
  static const serverHint = 'server_hint';
  static const serverDefaultLabel = 'server_default_label';
  static const serverInvalid = 'server_invalid';
  static const serverChangedRestart = 'server_changed_restart';
  static const resetToDefault = 'reset_to_default';
  static const appVersion = 'app_version';

  // In-app updates (sideloaded APK self-update)
  static const updateAvailable = 'update_available';
  static const updateDownload = 'update_download';
  static const updateDownloading = 'update_downloading';
  static const updateInstall = 'update_install';
  static const updateLater = 'update_later';
  static const updateError = 'update_error';
  static const updatePermissionDenied = 'update_permission_denied';
  static const updateRequiredTitle = 'update_required_title';
  static const updateRequiredBody = 'update_required_body';
  // Device approval (Admin → Devices on the site)
  static const devicePendingTitle = 'device_pending_title';
  static const devicePendingBody = 'device_pending_body';
  static const deviceBlockedTitle = 'device_blocked_title';
  static const deviceBlockedBody = 'device_blocked_body';
  static const deviceCode = 'device_code';
  static const deviceCheckAgain = 'device_check_again';
  static const updateInstallHint = 'update_install_hint';

  // Bookmarks
  static const addBookmark = 'add_bookmark';
  static const bookmarkSaved = 'bookmark_saved';
  static const bookmarks = 'bookmarks';
  static const bookmarkName = 'bookmark_name';
  static const bookmarkNameHint = 'bookmark_name_hint';
  static const noBookmarks = 'no_bookmarks';

  // Soundboard (shared meme clips)
  static const soundboard = 'soundboard';
  static const noMemes = 'no_memes';
  static const addMeme = 'add_meme';
  static const memeName = 'meme_name';
  static const memeNameHint = 'meme_name_hint';
  static const memeRecordHint = 'meme_record_hint';
  static const memePickFile = 'meme_pick_file';
  static const memeTooLong = 'meme_too_long';
  static const memeTooShort = 'meme_too_short';
  static const memeUploadFailed = 'meme_upload_failed';
  static const memeUploaded = 'meme_uploaded';
  static const memeCache = 'meme_cache';
  static const memeClearCache = 'meme_clear_cache';
  static const memeCacheCleared = 'meme_cache_cleared';
  static const memeMicDenied = 'meme_mic_denied';
  static const memeCacheClearBody = 'meme_cache_clear_body';

  // Accounts & groups
  static const signInSubtitle = 'sign_in_subtitle';
  static const continueWithGoogle = 'continue_with_google';
  static const googleNotSupported = 'google_not_supported';
  static const googleNotConfigured = 'google_not_configured';
  static const signInFailed = 'sign_in_failed';
  static const sessionExpired = 'session_expired';
  static const accountBlocked = 'account_blocked';
  static const unauthenticated = 'unauthenticated';
  static const groupNotFound = 'group_not_found';
  static const groupNotEmpty = 'group_not_empty';
  static const invalidInvite = 'invalid_invite';
  static const roomNotFound = 'room_not_found';
  static const signOut = 'sign_out';
  static const signOutConfirm = 'sign_out_confirm';
  static const groupsTab = 'groups_tab';
  static const groupsTitle = 'groups_title';
  static const groupsEmpty = 'groups_empty';
  static const groupsEmptyHint = 'groups_empty_hint';
  static const newGroup = 'new_group';
  static const group = 'group';
  static const groupNameHint = 'group_name_hint';
  static const chooseGroup = 'choose_group';
  static const createGroupFirst = 'create_group_first';
  static const joinGroup = 'join_group';
  static const join = 'join';
  static const inviteCode = 'invite_code';
  static const inviteCodeHint = 'invite_code_hint';
  static const inviteMembers = 'invite_members';
  static const inviteHint = 'invite_hint';
  static const createInvite = 'create_invite';
  static const resetInvite = 'reset_invite';
  static const disableInvite = 'disable_invite';
  static const members = 'members';
  static const membersCount = 'members_count';
  static const roomsCount = 'rooms_count';
  static const justMe = 'just_me';
  static const owner = 'owner';
  static const you = 'you';
  static const chatYou = 'chat_you';
  static const chatToday = 'chat_today';
  static const chatYesterday = 'chat_yesterday';
  static const remove = 'remove';
  static const removeMember = 'remove_member';
  static const removeMemberConfirm = 'remove_member_confirm';
  static const leaveGroup = 'leave_group';
  static const leaveGroupConfirm = 'leave_group_confirm';
  static const renameGroup = 'rename_group';
  static const deleteGroup = 'delete_group';
  static const deleteGroupHint = 'delete_group_hint';
  static const deleteGroupConfirm = 'delete_group_confirm';
  static const groupPrivateHint = 'group_private_hint';
  static const groupNoAccess = 'group_no_access';
  static const groupNoAccessHint = 'group_no_access_hint';
  static const noOtherGroups = 'no_other_groups';
  static const saveToGroups = 'save_to_groups';

  // Room access, move, local copy
  static const noAccessTitle = 'no_access_title';
  static const noAccessMessage = 'no_access_message';
  static const goBack = 'go_back';
  static const moveToGroup = 'move_to_group';
  static const roomMoved = 'room_moved';
  static const onDeviceAi = 'on_device_ai';
  static const onDeviceAiReady = 'on_device_ai_ready';
  static const onDeviceAiPreparing = 'on_device_ai_preparing';
  static const onDeviceAiUnsupported = 'on_device_ai_unsupported';
  static const onDeviceAiOff = 'on_device_ai_off';
  static const roomTransfer = 'room_transfer';
  static const roomTransferConfirm = 'room_transfer_confirm';
  static const roomTransferNone = 'room_transfer_none';
  static const roomTransferred = 'room_transferred';
  static const roomTransferNotFound = 'room_transfer_not_found';
  static const roomTransferLocked = 'room_transfer_locked';
  static const downloadFromServer = 'download_from_server';
  static const attachLocalCopy = 'attach_local_copy';
  static const attachHint = 'attach_hint';
  static const edit = 'edit';
  static const add = 'add';
  static const notifications = 'notifications';
  static const emojiVibration = 'emoji_vibration';
  static const notificationsUnavailable = 'notifications_unavailable';
  static const inviteToWatch = 'invite_to_watch';
  static const inviteAll = 'invite_all';
  static const inviteSent = 'invite_sent';
  static const inviteNoDevices = 'invite_no_devices';
  static const inviteFailed = 'invite_failed';
  static const open = 'open';
  static const quickMessages = 'quick_messages';
  static const quickNew = 'quick_new';
  static const quickEmpty = 'quick_empty';
  static const saveToDevice = 'save_to_device';
  static const savedToDevice = 'saved_to_device';
  static const saveToDeviceFailed = 'save_to_device_failed';

  // Public groups, recent releases, copy-room links
  static const publicGroups = 'public_groups';
  static const publicGroupsEmpty = 'public_groups_empty';
  static const publicGroupsEmptyHint = 'public_groups_empty_hint';
  static const publicBadge = 'public_badge';
  static const openGroup = 'open_group';
  static const makePublic = 'make_public';
  static const makePublicHint = 'make_public_hint';
  static const groupPublicHint = 'group_public_hint';
  static const notGroupOwner = 'not_group_owner';
  static const recentReleases = 'recent_releases';
  static const recentReleasesEmpty = 'recent_releases_empty';
  static const shareCopy = 'share_copy';
  static const shareCopyHint = 'share_copy_hint';
  static const copyRoomTitle = 'copy_room_title';
  static const copyToGroup = 'copy_to_group';
  static const shareLinkInvalid = 'share_link_invalid';
  static const legacyGroupCannotBePublic = 'legacy_group_cannot_be_public';
  // [app-room keys]
  static const roomEpisodes = 'room_episodes';
  static const roomEpisodeIsCurrent = 'room_episode_is_current';
  static const deleteVideo = 'delete_video';
  static const volume = 'volume';
  static const videoVolume = 'video_volume';
  static const voiceVolume = 'voice_volume';
  static const deleteVideoHint = 'delete_video_hint';
  static const deleteVideoChoose = 'delete_video_choose';
  static const deleteVideoCurrent = 'delete_video_current';
  static const videoDeleted = 'video_deleted';
  static const roomHasNoVideo = 'room_has_no_video';
  static const roomEpisodesNotSupported = 'room_episodes_not_supported';
  static const roomEpisodeLinkUnsupported = 'room_episode_link_unsupported';
  static const roomEpisodeNotFound = 'room_episode_not_found';
  static const roomEpisodeTitleRequired = 'room_episode_title_required';
  static const roomEpisodeNeedsSource = 'room_episode_needs_source';
  static const roomEpisodeBusy = 'room_episode_busy';
  static const roomEpisodeAdded = 'room_episode_added';
  static const roomEpisodeAddFailed = 'room_episode_add_failed';
  static const roomEpisodeAddFile = 'room_episode_add_file';
  static const roomEpisodeAddLink = 'room_episode_add_link';
  static const roomEpisodeAddFromShow = 'room_episode_add_from_show';
  static const roomEpisodeAddNext = 'room_episode_add_next';
  static const roomEpisodeFindingNext = 'room_episode_finding_next';
  static const cameraTurnOn = 'camera_turn_on';
  static const cameraTurnOff = 'camera_turn_off';
  static const cameraYou = 'camera_you';
  static const cameraSwitch = 'camera_switch';
  static const cameraMakeBig = 'camera_make_big';
  static const cameraNormalSize = 'camera_normal_size';
  static const cameraReturn = 'camera_return';
  static const cameraHide = 'camera_hide';
  static const cameraHidden = 'camera_hidden';
  static const cameraFullCall = 'camera_full_call';
  static const cameraBackToMovie = 'camera_back_to_movie';
  static const cameraFullMessage = 'camera_full_message';
  static const cameraOffMessage = 'camera_off_message';
  static const cameraPermissionMessage = 'camera_permission_message';
  static const cameraFailedMessage = 'camera_failed_message';
  static const chatHide = 'chat_hide';
  static const chatShow = 'chat_show';
  static const cameraShowHere = 'camera_show_here';
  static const cameraHideSide = 'camera_hide_side';
  static const topcinemaNoNewerEpisode = 'topcinema_no_newer_episode';
  static const topcinemaShowNotFound = 'topcinema_show_not_found';
  static const roomEpisodeTitleHint = 'room_episode_title_hint';
  static const roomEpisodeLinkHint = 'room_episode_link_hint';
  static const roomEpisodeAddConfirm = 'room_episode_add_confirm';
  static const roomEpisodeRename = 'room_episode_rename';
  static const roomEpisodeDelete = 'room_episode_delete';
  static const roomEpisodeDeleteConfirm = 'room_episode_delete_confirm';
  static const roomEpisodeNow = 'room_episode_now';
  static const roomEpisodeLastAt = 'room_episode_last_at';
  static const roomEpisodePrev = 'room_episode_prev';
  static const roomEpisodeNext = 'room_episode_next';
  static const roomEpisodesEmpty = 'room_episodes_empty';
  static const roomEpisodeAdding = 'room_episode_adding';
  static const roomReplayReactions = 'room_replay_reactions';
  static const roomReplayOn = 'room_replay_on';
  static const roomReplayOff = 'room_replay_off';
  static const roomCopyFound = 'room_copy_found';
  static const roomCopyFoundHint = 'room_copy_found_hint';
  static const roomUseDeviceCopy = 'room_use_device_copy';
  static const roomOtherOptions = 'room_other_options';
  static const roomSizeMismatch = 'room_size_mismatch';
  static const roomSizeMismatchHint = 'room_size_mismatch_hint';
  static const roomUseAnyway = 'room_use_anyway';
  static const roomNotManager = 'room_not_manager';
  static const roomScheduleOutOfRange = 'room_schedule_out_of_range';
  static const roomHostOnlyLocked = 'room_host_only_locked';
  static const roomReadyCheck = 'room_ready_check';
  static const roomReadyAsk = 'room_ready_ask';
  static const roomImReady = 'room_im_ready';
  static const roomNotYet = 'room_not_yet';
  static const roomStartAnyway = 'room_start_anyway';
  static const roomReadyStarted = 'room_ready_started';
  static const roomReadyEnded = 'room_ready_ended';
  static const roomResumeTitle = 'room_resume_title';
  static const roomResumeFrom = 'room_resume_from';
  static const roomStartOver = 'room_start_over';
  static const roomSchedule = 'room_schedule';
  static const roomScheduleSet = 'room_schedule_set';
  static const roomScheduleClear = 'room_schedule_clear';
  static const roomScheduleSaved = 'room_schedule_saved';
  static const roomScheduleCleared = 'room_schedule_cleared';
  static const roomScheduleNone = 'room_schedule_none';
  static const roomRsvpComing = 'room_rsvp_coming';
  static const roomRsvpLater = 'room_rsvp_later';
  static const roomRsvpDeclined = 'room_rsvp_declined';
  static const roomRsvpWaiting = 'room_rsvp_waiting';
  static const roomRsvpNote = 'room_rsvp_note';
  static const roomRsvpNoteHint = 'room_rsvp_note_hint';
  static const roomRsvpTitle = 'room_rsvp_title';

  // [app-groups keys]
  static const muteGroup = 'mute_group';
  static const unmuteGroup = 'unmute_group';
  static const groupMuted = 'group_muted';
  static const groupUnmuted = 'group_unmuted';
  /// `{time}` = local time (today) or short date + time.
  static const roomStartsAt = 'room_starts_at';
  /// `{min}` = whole minutes left (under an hour).
  static const roomStartsIn = 'room_starts_in';

  // v2: sources, empty and stream rooms
  static const typeStream = 'type_stream';
  static const typeStreamDesc = 'type_stream_desc';
  static const streamLinkHint = 'stream_link_hint';
  static const typeEmpty = 'type_empty';
  static const streamAction = 'stream_action';
  static const downloadAction = 'download_action';
  static const streamOrDownload = 'stream_or_download';
  static const streamOrDownloadHint = 'stream_or_download_hint';
  static const emptyRoomTitle = 'empty_room_title';
  static const emptyRoomWaiting = 'empty_room_waiting';
  static const emptyRoomHint = 'empty_room_hint';
  static const addVideo = 'add_video';
  static const addVideoLink = 'add_video_link';
  static const addVideoMagnet = 'add_video_magnet';
  static const addVideoSources = 'add_video_sources';
  static const useTitle = 'use_title';
  static const emptyRoomOptional = 'empty_room_optional';
  static const chooseSource = 'choose_source';
  static const videoAdded = 'video_added';
  static const needLink = 'need_link';
  static const sourceNotFound = 'source_not_found';
  static const sourceWhichTitle = 'source_which_title';
  static const sourceUnavailable = 'source_unavailable';
  static const sourceTimeout = 'source_timeout';
  static const sourceNotAvailable = 'source_not_available';
  static const sourceBlockedHost = 'source_blocked_host';
  static const sourceNameHint = 'source_name_hint';
  static const sourceNameOrLinkHint = 'source_name_or_link_hint';
  static const sourceFind = 'source_find';
  static const sourceChooseMirror = 'source_choose_mirror';
  static const sourceMirror = 'source_mirror';
  static const streamBadLink = 'stream_bad_link';
  static const streamNotVideo = 'stream_not_video';
  static const streamBadRef = 'stream_bad_ref';
  static const streamDisabled = 'stream_disabled';
  static const streamFailed = 'stream_failed';
  static const roomHasVideo = 'room_has_video';
  static const roomStreamOnly = 'room_stream_only';

  // Release alerts (English only; Arabic falls back to English)
  static const releasesTitle = 'releases_title';
  static const releasesEmpty = 'releases_empty';
  static const releasesTurnOff = 'releases_turn_off';
  static const releasesTurnOn = 'releases_turn_on';
  static const releasesOff = 'releases_off';
  static const releasesOn = 'releases_on';
  static const releasesCinema = 'releases_cinema';
  static const releasesDigital = 'releases_digital';
  static const moreOptions = 'more_options';
  static const roomNoPermission = 'no_permission';
  static const roomPrivileges = 'room_privileges';
  static const roomPrivilegesAll = 'room_privileges_all';
  static const roomPrivilegesAllHint = 'room_privileges_all_hint';
  static const roomPrivilegesNoMembers = 'room_privileges_no_members';
  static const roomPrivilegesSaved = 'room_privileges_saved';
  static const roomPrivControl = 'room_priv_control';
  static const roomPrivAdd = 'room_priv_add';
  static const roomPrivEdit = 'room_priv_edit';
  static const roomPrivSubtitles = 'room_priv_subtitles';
  static const subtitleForMe = 'subtitle_for_me';
  static const subtitleForEveryone = 'subtitle_for_everyone';
  static const subtitleChooseTarget = 'subtitle_choose_target';
  static const subtitlePersonalOn = 'subtitle_personal_on';
  static const subtitleUseGeneral = 'subtitle_use_general';
  static const subtitleGeneralOn = 'subtitle_general_on';
  static const subtitleSaveFile = 'subtitle_save_file';
  static const subtitleSaved = 'subtitle_saved';
  static const subtitleSaveFailed = 'subtitle_save_failed';

  // ---- Downloads page (YouTube, Instagram, TikTok…) ----
  static const socialDownloads = 'social_downloads';
  static const socialDlHint = 'social_dl_hint';
  static const socialDlPaste = 'social_dl_paste';
  static const socialDlGet = 'social_dl_get';
  static const socialDlReading = 'social_dl_reading';
  static const socialDlEmpty = 'social_dl_empty';
  static const socialDlBest = 'social_dl_best';
  static const socialDlAudio = 'social_dl_audio';
  static const socialDlVideo = 'social_dl_video';
  static const socialDlNoLink = 'social_dl_no_link';
  static const socialDlAndroidOnly = 'social_dl_android_only';
  static const socialDlUnsupported = 'social_dl_unsupported';
  static const socialDlDrm = 'social_dl_drm';
  static const socialDlPrivate = 'social_dl_private';
  static const socialDlUnavailable = 'social_dl_unavailable';
  static const socialDlNoSpace = 'social_dl_no_space';
  static const socialDlNetwork = 'social_dl_network';
  static const socialDlFailed = 'social_dl_failed';
  static const socialDlLimit = 'social_dl_limit';
  static const socialDlFileGone = 'social_dl_file_gone';
  static const socialDlAgain = 'social_dl_again';
  static const socialDlWaiting = 'social_dl_waiting';
  static const socialDlVideos = 'social_dl_videos';
  static const socialDlSelectAll = 'social_dl_select_all';
  static const socialDlDownloadPicked = 'social_dl_download_picked';
  static const socialDlQualityAll = 'social_dl_quality_all';
  static const socialDlUpTo = 'social_dl_up_to';
  static const socialDlStorage = 'social_dl_storage';
  static const socialDlStorageUsed = 'social_dl_storage_used';
  static const socialDlKeepAtMost = 'social_dl_keep_at_most';
  static const socialDlNoLimit = 'social_dl_no_limit';
  static const socialDlStorageNote = 'social_dl_storage_note';
  static const socialDlPreparing = 'social_dl_preparing';

  // Moby helper
  static const mobyHelper = 'moby_helper';
  static const mobyHelperHint = 'moby_helper_hint';
  static const mobyActOpen = 'moby_act_open';
  static const mobyActSearch = 'moby_act_search';
  static const mobyActCreateGroup = 'moby_act_create_group';
  static const mobyActDownload = 'moby_act_download';
  static const mobyConfirmCreateGroup = 'moby_confirm_create_group';
  static const mobyConfirmDownload = 'moby_confirm_download';
  static const customServerDown = 'custom_server_down';
  static const customServerUseOfficial = 'custom_server_use_official';
}
