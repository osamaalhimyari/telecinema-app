# 🎬 التغييرات / Changes

## 🚀 الإصدار 1.0.5 (build 21) / Version 1.0.5 (build 21)

> ⚠️ **مهم / Important:** حجب الإعلانات وروابط Google Drive على الموقع تحتاج رفع السيرفر الجديد.
> Ad blocking and Google Drive links on the website need the new server build uploaded.

### 🔤 خط Cairo / Cairo font

**🇸🇦 عربي**
- ✍️ النص العربي يظهر بخط **Cairo** في كل التطبيق.

**🇬🇧 English**
- ✍️ Arabic text is drawn in the **Cairo** font across the app.

### ➕ زر «استخدام» وإنشاء الغرفة / "Use" button and creating a room

**🇸🇦 عربي**
- 🎬 زر **إنشاء غرفة** في صفحة الفيلم أو المسلسل صار اسمه **استخدام**.
- 🧾 يفتح شاشة إنشاء الغرفة العادية مع قائمة المصادر كاملة: تورنت، رابط تحميل، بث، YouTube، Telegram، رفع ملف، تشغيل محلي.
- ⏳ الرابط اختياري: اتركه فارغاً لإنشاء الغرفة الآن وإضافة الفيديو من داخلها.
- 🎞️ زر **إضافة فيديو** داخل الغرفة الفارغة يفتح نفس قائمة المصادر.
- 🔘 أزرار المصادر في صفحة العنوان صارت داخل زر واحد **اختر المصدر**.
- ▶️ غرفة YouTube ترسل الرابط الآن (كان لا يُرسل).

**🇬🇧 English**
- 🎬 The **Create room** button on a movie or series page is now called **Use**.
- 🧾 It opens the normal create-room screen with the full source list: Torrent, Download link, Stream, YouTube, Telegram, Upload file, Play locally.
- ⏳ The link is optional: leave it blank to create the room now and add the video inside it.
- 🎞️ **Add video** inside an empty room opens the same source list.
- 🔘 The source buttons on a title page are now behind one **Choose a source** button.
- ▶️ A YouTube room now sends its link (it was not sent before).

### 🎞️ عدة فيديوهات في الغرفة / Several videos in a room

**🇸🇦 عربي**
- 🏷️ اسم الفيديو الذي يعمل الآن يظهر في الأعلى بجانب اسم الغرفة. إذا لم يكن له اسم يظهر رقمه.
- ⚡ اضغط على الاسم لفتح قائمة الفيديوهات والانتقال إلى غيره بسرعة.
- 🎬 زر جديد في القائمة **جلبه من صفحة العمل**: يفتح صفحة المسلسل، والرابط الذي تختاره هناك يُضاف للغرفة كفيديو جديد.
- ℹ️ هذا الزر يعرض مصادر الروابط المباشرة فقط (بدون تورنت)، ويظهر في الغرف التي أُنشئت من صفحة عمل.

**🇬🇧 English**
- 🏷️ The playing video's name shows at the top beside the room name. If it has no name, its number shows.
- ⚡ Tap the name to open the video list and jump to another one quickly.
- 🎬 A new button in the list, **Get it from the show page**: it opens the show's page, and the link you pick there is added to the room as a new video.
- ℹ️ That button offers direct-link sources only (no torrents), and appears in rooms created from a show page.

### 🔖 الإشارات المرجعية / Bookmarks

**🇸🇦 عربي**
- 🎞️ كل فيديو له إشاراته الخاصة.
- 🕒 السطر يظهر هكذا: `20:04 · الاسم` (اسم الإشارة، أو اسم الفيديو إذا لم يكن لها اسم).
- 🛠️ إصلاح: أول إشارة تحفظها كانت لا تظهر.

**🇬🇧 English**
- 🎞️ Each video has its own bookmarks.
- 🕒 A row reads `20:04 · name` (the bookmark's name, or the video's name when it has none).
- 🛠️ Fix: the first bookmark you saved did not appear.

### 📥 قائمة روابط التحميل / Download links list

**🇸🇦 عربي**
- 📋 كل رابط في سطرين: الجودة (`1080p FHD`) وتحتها الحجم (`3.4 GB` أو `596 MB`).
- ⬆️ معدل التحميل (seeders) يظهر كرقم منفصل في طرف السطر، للتورنت فقط.
- 🔗 رابط مشاركة Google Drive يُقبل كما هو في **بث** و**رابط تحميل**، ويتحول تلقائياً إلى رابط الملف المباشر.

**🇬🇧 English**
- 📋 Each link takes two lines: the quality (`1080p FHD`) and under it the size (`3.4 GB` or `596 MB`).
- ⬆️ The download rate (seeders) is a separate number at the end of the row, for torrents only.
- 🔗 A Google Drive share link is accepted as it is in **Stream** and **Download link**, and is turned into the direct file link automatically.

### 🛡️ حجب الإعلانات في المتصفح / Ad blocking in the browser

**🇸🇦 عربي**
- 🚫 المتصفح داخل التطبيق يحجب طلبات مواقع الإعلانات والنوافذ المنبثقة (قائمة من 3,577 موقعاً).
- 📃 قائمة الروابط لا تعرض روابط الإعلانات.
- ↩️ إذا حاولت الصفحة تحويلك إلى موقع إعلاني، يبقى المتصفح على الصفحة.
- ⚙️ من لوحة الإدارة: الإعدادات ← In-app browser ← تشغيل أو إيقاف الحجب، وإضافة مواقع أخرى للحجب.

**🇬🇧 English**
- 🚫 The in-app browser drops requests to ad and popup sites (a list of 3,577 hosts).
- 📃 The links list does not show ad links.
- ↩️ If a page tries to send you to an ad site, the browser stays on the page.
- ⚙️ In the admin: Settings → In-app browser → turn blocking on or off, and add more hosts to block.
