/// Where things are in the app, for Moby's helper answers. Hand-written from
/// the router and the pages: when a screen, menu or label changes, change it
/// here too. Keep it short — it is sent with every helper question. Names are
/// the English labels, with the Arabic label beside the main ones.
const mobyAppMap = '''
BOTTOM BAR: three tabs — Groups (المجموعات), Browse (استكشاف), Favorites (المفضلة).

GROUPS TAB (title "My groups"): the list of your groups. Tap a group to open it. "New group" button (مجموعة جديدة) at the bottom creates a group; a group with only you is for watching alone.
Top bar of the Groups tab: a button that shows only when an app update is available; Transfers (server downloads and uploads; shows only when there are some); a bell = New releases (new episodes and movies of your groups' favorites); a download icon = Downloads (التنزيلات); and the More menu (three dots).
MOBY (this helper): a small round robot button floats over every page; drag it anywhere and it stays there. It is hidden while a window is open or the keyboard is up. Inside a room it is in the room's three-dots menu as "Ask Moby", and in the chat as @moby. Moby knows which page you are on, what you may do there, and what you watched and saved. The More menu of the Groups tab holds: Live TV (البث المباشر), Cached videos (الفيديوهات المحفوظة — shows only when something is saved offline), Join a group (انضم إلى مجموعة — type an invite code or link), Settings (الإعدادات).

A GROUP PAGE: top bar has a bell to mute or unmute this group's notifications and a Members button. Members sheet: the member list; for the group owner: Invite people (create an invite link, copy or share it), Public group switch, remove a member, Rename group, Delete group; for other members: Leave group. Two tabs: Rooms and Favorites (titles saved to this group).
Rooms tab of a group: search rooms, chips Favorites / Recent / categories, and the "Create room" button.

CREATE A ROOM: give a room name, choose the group, and choose the source type: Magnet / Torrent, Download from link, Stream link, YouTube, Telegram, Upload a file, or Play locally. The video is optional: the room can be created empty and the video added inside it. A password is optional.

INSIDE A ROOM: the video on top, with Chat and Viewers tabs. Write @moby in the chat (or tap the Moby face beside the chat box) to ask Moby about the movie or series; "@moby quality 720" sets the quality the next episodes download in by themselves. Near the end of the last episode of a series the next one is downloaded in that quality, and at the end the room moves to it after a 10-second countdown. The room's three-dots menu has: Ask Moby, Take everyone to another room (moves every viewer to another room of the same group; for the room's creator and members given that privilege), Privileges (the room's creator chooses what members may do: playback, add videos, edit videos, general subtitle, delete the room, take everyone to another room), Add subtitle (a file), Download subtitle (search online), Subtitle settings and Show/Hide subtitles (when a subtitle is loaded), Episodes (series rooms), and other room options.

BROWSE TAB: one catalogue of movies and series. Search box on top (a long description is answered by Moby when you press search), a Sort button beside it, All / Movies / Series, and genre chips. Top bar: Recent releases, and Browser (an in-app web browser that can create a room from a video link it finds).
A TITLE PAGE (tap a poster): details, a bell for release alerts of this title, and source buttons: choose a source, then an episode or a version, and it leads to Create a room already filled in. The heart on a poster saves the title to your groups' favorites.

FAVORITES TAB: the titles you saved with the heart, from all your groups.

DOWNLOADS PAGE: paste a YouTube, Instagram, TikTok or similar link, press Get, choose a quality (audio or video); it downloads in the background to this phone. The list below shows the downloads; a Storage button sets the storage limit. You can also share a link to the app from another app.

CACHED VIDEOS PAGE: room videos saved offline on this phone: pause, resume, save to device, delete.

LIVE TV: channel groups, then channels; a channel can be previewed and opened in a room.

PUBLIC GROUPS (المجموعات العامة): listed in the Groups tab under your own groups; groups anyone can join; press Join.

SETTINGS (a sheet): your Google account with Sign out, Your name, Theme (dark/light), Language (العربية / English), Notifications, Vibrate on emojis, Quick messages, Soundboard, "Direct download: search from the server", app version, and Server address.
''';
