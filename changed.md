# 🎬 التغييرات

> ⚠️ **مهم قبل النشر:**
> - السيرفر: ارفع السيرفر الجديد وشغّل `node ace migration:run` (3 migrations جديدة). بدون ذلك: أسماء الغرف الجديدة، سجل المشاهدة، وظهور رد Moby باسمه في المحادثة لا تعمل.
> - Firebase: Moby يحتاج **AI Logic** و **App Check**، وعنوان السيرفر يُقرأ من **Remote Config** (المفتاح `server_base_url`).
> - ارفع ملفات APK الثلاثة معاً كإصدار واحد.

## 🤖 Moby (المساعد الذكي)
- 🔎 **بحث بالوصف:** في Browse اكتب وصفاً طويلاً للفيلم أو المسلسل، حقل البحث يكبر، واضغط بحث ليجده Moby.
- 💬 **في محادثة الغرفة:** اكتب `@moby` ثم سؤالك، ويرد Moby باسمه.
- 🧭 **Ask Moby:** زر عائم في صفحة Groups على شكل روبوت متحرك. يخبرك أين تجد أي شيء في التطبيق، ويعرض زراً لفتحه.
- 🙂 وجه الروبوت يتغير: ينتظر، يستمع، يفكر، يبتسم عند الإجابة، ويحزن عند الفشل.
- ✅ يستطيع فتح الصفحات، البحث في Browse، إنشاء مجموعة، وتنزيل رابط. أي شيء ينشئ أو يغيّر يطلب تأكيدك أولاً.
- 🛡️ **حماية:** قواعد ثابتة، قائمة أفعال محددة فقط، تنظيف الإجابات من الروابط، وحد 4 طلبات في الدقيقة و40 في الساعة لكل جوال.
- 🌐 يرد بلغة السؤال.

## ⬇️ التنزيل من مواقع التواصل
- 📥 صفحة **Downloads**: الصق رابط YouTube أو Instagram أو TikTok وغيرها واختر الجودة (الصوت أولاً ثم الفيديو).
- 📤 **مشاركة:** من أي تطبيق اضغط Share ثم TeleCinema، تظهر الجودات مباشرة والتنزيل يكمل في الخلفية مع إشعار التقدم.
- 🎵 MP3 يعمل على كل الجوالات، ودعم قوائم التشغيل، إعادة التنزيل، وحد للتخزين.
- 🔽 زر Downloads صار أيقونة في الشريط العلوي لصفحة Groups.

## 🎞️ الأفلام والمسلسلات
- 🎭 في صفحة الفيلم أو المسلسل: **عناوين مشابهة** والممثلون، مع فلترة حسب الممثل.
- 📺 اضغط على أي حلقة لفتح صفحتها (الصورة، التقييم، التاريخ، القصة) وزر **Watch this episode** يجلب هذه الحلقة فقط من Torrent أو Direct download.
- 🏷️ اسم الغرفة صار اسم العمل فقط مثل "Breaking Bad"، والحلقة "S1E1 (Pilot)".
- ❓ إذا تشابهت الأسماء (مثل Dune) يختار حسب السنة، وإن لم يتأكد يسألك "Which one did you mean?".

## 🎬 داخل الغرفة
- ⏭️ سهم الحلقة التالية في آخر حلقة يفتح الجودات مباشرة لإضافتها.
- 🔒 الفيديو والصوت والمايك يستمرون والشاشة مقفلة (الكاميرا تتوقف وتعود عند فتح الشاشة).
- 💬 شكل جديد للمحادثة: رسائلك في جهة ورسائل الآخرين في الجهة الأخرى مع الاسم والصورة والوقت.
- ↔️ في الوضع الأفقي: الإيموجي عمودياً والأزرار أفقياً، ويبدآن في الزاوية العليا دون تغطية بعضهما (السحب ما زال يعمل).
- ◀️▶️ أزرار السابق والتالي أُزيلت من لوحة الأزرار، وبقيت الأسهم على أطراف الفيديو.
- 📳 إعداد جديد **Vibrate on emojis** لإيقاف الاهتزاز عند الإيموجي.

## 👥 المجموعات
- 🌍 المجموعات العامة تظهر في نفس صفحة Groups تحت مجموعاتك.

## ⚙️ النظام
- 🌐 **عنوان السيرفر من Firebase:** إذا تغيّر الدومين غيّره من Remote Config وينتقل التطبيق إليه (https فقط، وبعد التأكد أن السيرفر الجديد يرد).
- 🗂️ **سجل المشاهدة** في السيرفر (جدول `watch_history`): يبقى حتى بعد حذف الغرفة، وسطر واحد لكل مستخدم وعمل وحلقة. لا توجد له شاشة بعد.
- 📦 APK لكل نوع جوال: حوالي 27 إلى 29 ميغابايت بدل 205.
- 🐞 تقارير الأعطال عبر Firebase Crashlytics.

---

# 🎬 Changes

> ⚠️ **Important before release:**
> - Server: upload the new server and run `node ace migration:run` (3 new migrations). Without it, the new room names, the watch history and Moby replying under its own name in chat do not work.
> - Firebase: Moby needs **AI Logic** and **App Check**, and the server address is read from **Remote Config** (key `server_base_url`).
> - Upload the three APK files together as one version.

## 🤖 Moby (the AI helper)
- 🔎 **Search by description:** in Browse, write a long description of the movie or series; the search field grows, press search and Moby finds it.
- 💬 **In room chat:** write `@moby` and your question; Moby replies under its own name.
- 🧭 **Ask Moby:** a floating animated robot button on the Groups page. It tells you where anything is in the app and offers a button to open it.
- 🙂 The robot's face changes: waiting, listening, thinking, smiling on an answer, sad on a failure.
- ✅ It can open pages, search Browse, create a group and download a link. Anything that creates or changes asks you first.
- 🛡️ **Protection:** fixed rules, a fixed list of actions only, links cleaned from answers, and a limit of 4 requests a minute and 40 an hour per phone.
- 🌐 It answers in the language of the question.

## ⬇️ Downloads from social media
- 📥 **Downloads** page: paste a YouTube, Instagram, TikTok or similar link and pick a quality (audio first, then video).
- 📤 **Share:** from any app press Share, then TeleCinema; the qualities show at once and the download continues in the background with a progress notification.
- 🎵 MP3 works on all phones, plus playlists, download again, and a storage limit.
- 🔽 Downloads is now an icon in the top bar of the Groups page.

## 🎞️ Movies and series
- 🎭 On a movie or series page: **similar titles** and the cast, with a filter by actor.
- 📺 Tap any episode to open its page (picture, rating, date, plot); **Watch this episode** fetches only that episode from Torrent or Direct download.
- 🏷️ The room name is now the show name only, like "Breaking Bad", and the episode is "S1E1 (Pilot)".
- ❓ When names are alike (such as Dune) it picks by year, and when not sure it asks "Which one did you mean?".

## 🎬 Inside a room
- ⏭️ The next-episode arrow on the last episode opens the qualities directly to add it.
- 🔒 Video, sound and mic keep going with the screen locked (the camera pauses and returns on unlock).
- 💬 New chat layout: your messages on one side, others on the other side with name, picture and time.
- ↔️ In landscape: emojis open vertically and controls horizontally, and both start in the top corner without covering each other (dragging still works).
- ◀️▶️ The previous and next buttons were removed from the controls; the arrows on the video edges remain.
- 📳 New setting **Vibrate on emojis** to turn off the vibration on emojis.

## 👥 Groups
- 🌍 Public groups are listed on the same Groups page, under your groups.

## ⚙️ System
- 🌐 **Server address from Firebase:** if the domain changes, change it in Remote Config and the app moves to it (https only, and after the new server answers).
- 🗂️ **Watch history** on the server (table `watch_history`): kept even after a room is deleted, one row per user, title and episode. It has no screen yet.
- 📦 One APK per phone type: about 27 to 29 MB instead of 205.
- 🐞 Crash reports through Firebase Crashlytics.
