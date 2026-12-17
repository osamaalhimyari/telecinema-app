# 🎬 التغييرات

## 🚀 الإصدار 1.0.5 (build 22)

> ⚠️ **مهم:** هذه النسخة تحتاج رفع السيرفر الجديد أولاً (شاشة الصلاحيات وروابط TopCinema والرد على الدعوات تحتاج السيرفر الجديد).

### 🌍 TopCinema خارج السعودية
- 🛠️ إصلاح: إنشاء غرفة من «تحميل مباشر» كان يعمل فقط في السعودية أو مع VPN.
- 🌐 الموقع يحوّل الزائر إلى عنوان مختلف حسب بلده، والتطبيق صار يتبع هذا التحويل.
- 🔁 البحث يبدأ من السيرفر، وإذا لم يجد نتيجة يبحث الجوال تلقائياً.
- ⚙️ خيار جديد في **الإعدادات**: **التحميل المباشر: البحث من السيرفر** (مفعّل افتراضياً، وإذا أغلقته يبدأ البحث من الجوال).

### 🔐 صلاحيات الأعضاء
- 👑 منشئ الغرفة يحدد ماذا يستطيع كل عضو أن يفعل: القائمة ← **الصلاحيات**.
- 🎚️ خمس صلاحيات لكل عضو: **التشغيل**، **إضافة فيديوهات وحلقات**، **تعديل وحذف الفيديوهات والحلقات**، **الترجمة العامة**، **حذف الغرفة**.
- 👥 سطر **كل الأعضاء** يغيّر الصلاحية للجميع مرة واحدة.
- ⚡ التغيير يصل لكل من في الغرفة فوراً بدون إعادة فتحها.
- 🔒 بشكل افتراضي: التشغيل والترجمة العامة مفعّلة، والإضافة والتعديل لمنشئ الغرفة فقط، وحذف الغرفة لمنشئها ومالك المجموعة.

### 📨 الرد على الدعوة
- ✅ العضو المدعو يختار **سأحضر** أو **لن أحضر** أو **لاحقاً** داخل الغرفة، ويكتب ملاحظة إذا أراد.
- 🔔 في Android يرد من الإشعار نفسه: **سأحضر**، **لن أحضر**، **إضافة ملاحظة**، بدون فتح التطبيق.
- 👀 داخل الغرفة ترى رد كل عضو وملاحظته، ومن لم يرد بعد.

### ⏭️ إضافة الحلقة التالية بضغطة
- 🎬 في قائمة الحلقات زر جديد: **إضافة الحلقة بعد S01E01**.
- ⚡ يفتح الجودات مباشرة مع حقل الاسم، واختيار الجودة يبدأ التحميل.
- 🔢 يحسب الحلقة التالية بنفسه: S01E01 ← S01E02، وبعد آخر حلقة في الموسم ← S02E01.
- 🧠 يتذكر اسم المسلسل والرابط الذي اخترته في «التحميل المباشر»، فلا تعيد الخطوات.
- ↩️ الأزرار القديمة باقية لإضافة حلقة مختلفة.

### 📱 الرسائل في الوضع العمودي
- 💭 عندما تكون المحادثة مصغّرة أو تكون في صفحة المشاهدين، تظهر الرسائل الجديدة فوق الفيديو مثل الوضع الأفقي.

### 💬 ترجمة خاصة بك
- 🙋 اختر ترجمة **لي فقط**: من البحث أو من ملف `.srt` / `.vtt`. تظهر على جهازك فقط ولا تُحفظ على السيرفر.
- ↩️ **استخدام الترجمة العامة** يرجعك لترجمة الغرفة.
- 💾 **حفظ ملف الترجمة** يحفظ الترجمة الظاهرة على جهازك.
- 🔤 ملفات الترجمة العربية القديمة (Windows-1256) تظهر بشكل صحيح.

### 🙈 إخفاء الترجمة وخلفيتها
- 👁️ القائمة ← **إخفاء الترجمة** / **إظهار الترجمة**.
- ⬛ إعدادات الترجمة ← **الخلفية**: بدون، أسود شفاف، أسود.
- 📱 الاختيار لجهازك فقط ويبقى محفوظاً.

### 🏷️ اسم الفيديو
- 🎞️ في الغرف ذات الفيديو الواحد يظهر اسم الملف بجانب اسم الغرفة أيضاً.

---

# 🎬 Changes

## 🚀 Version 1.0.5 (build 22)

> ⚠️ **Important:** This build needs the new server uploaded first (the Privileges screen, the TopCinema links and the invite answers need the new server).

### 🌍 TopCinema outside Saudi Arabia
- 🛠️ Fix: creating a room from "Direct download" worked only in Saudi Arabia or with a VPN.
- 🌐 The site sends visitors to a different address by country; the app now follows it.
- 🔁 The server searches first; when it finds nothing, the phone searches automatically.
- ⚙️ New option in **Settings**: **Direct download: search from the server** (on by default; turn it off to search from the phone first).

### 🔐 Member privileges
- 👑 The room's creator chooses what each member can do: menu → **Privileges**.
- 🎚️ Five privileges per member: **Playback**, **Add videos & episodes**, **Edit / delete videos & episodes**, **General subtitle**, **Delete room**.
- 👥 The **All members** row changes a privilege for everyone at once.
- ⚡ Changes reach everyone in the room at once, without reopening it.
- 🔒 By default: playback and the general subtitle are on; adding and editing stay with the creator, and deleting the room with the creator and the group owner.

### 📨 Answering an invite
- ✅ An invited member picks **Coming**, **Can't come** or **Later** in the room, and can write a note.
- 🔔 On Android they can answer from the notification itself: **Coming**, **Can't come**, **Add a note**, without opening the app.
- 👀 In the room you see each member's answer and note, and who has not answered yet.

### ⏭️ Add the next episode in one tap
- 🎬 A new button in the episodes list: **Add the episode after S01E01**.
- ⚡ It opens the qualities at once with the name field; picking a quality starts the download.
- 🔢 It works out the next episode: S01E01 → S01E02, and after a season's last episode → S02E01.
- 🧠 It remembers the show's name and the link you picked in "Direct download", so the steps are skipped.
- ↩️ The old buttons stay, to add a different episode.

### 📱 Messages in the vertical view
- 💭 When the chat is made small, or you are on the Viewers tab, new messages show over the video, as in the horizontal view.

### 💬 Your own subtitle
- 🙋 Pick a subtitle **For me only**: from the search or from an `.srt` / `.vtt` file. It shows on your device only and is not saved on the server.
- ↩️ **Use the general subtitle** goes back to the room's subtitle.
- 💾 **Save subtitle file** saves the subtitle now on screen to your device.
- 🔤 Old Arabic subtitle files (Windows-1256) show correctly.

### 🙈 Hide subtitles and their background
- 👁️ Menu → **Hide subtitles** / **Show subtitles**.
- ⬛ Subtitle settings → **Background**: None, See-through black, Black.
- 📱 The choice is for your device only and is remembered.

### 🏷️ Video name
- 🎞️ In rooms with a single video, the file name now shows beside the room name too.
