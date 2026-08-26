# 🎬 التغييرات / Changes

## 😀 لوحة الإيموجي أصبحت من السيرفر / Server-driven emoji palette

**🇸🇦 عربي**
- 🗂️ قائمة الإيموجي لم تعد مثبّتة داخل التطبيق — تصل الآن **من السيرفر** ويتحكم بها الأدمن بالكامل (إضافة/حذف/ترتيب/أقسام).
- 🚀 عند فتح التطبيق يجلب الكتالوج ويحفظه في **ذاكرة الجهاز (كاش)** — فيعمل حتى بدون إنترنت.
- 📶 إذا فشل الجلب عند التشغيل (لا يوجد إنترنت)، يعيد المحاولة تلقائيًا **عند دخول أي غرفة**.
- 🔄 عندما يعدّل الأدمن الكتالوج، تصل التغييرات للتطبيق **فورًا عبر السوكت** دون انتظار إعادة التشغيل.
- 🧩 شبكة اختيار الإيموجي في «إنشاء غرفة» أصبحت **مقسّمة بعناوين** (وجوه، قلوب، إيماءات…) حسب ترتيب الأدمن.
- ✅ الإيموجيات المحددة مسبقًا للغرفة الجديدة يحددها الأدمن أيضًا.

**🇬🇧 English**
- 🗂️ The emoji list is no longer hardcoded in the app — it now comes **from the server**, fully controlled by the admin (add / delete / reorder / sections).
- 🚀 On launch the app fetches the catalogue and saves it to **on-device cache** — so it works even offline.
- 📶 If the launch fetch fails (no internet), it retries automatically **when entering any room**.
- 🔄 When the admin edits the catalogue, changes reach the app **instantly over the socket** — no restart needed.
- 🧩 The emoji grid in "Create room" is now **split into sections** (smileys, hearts, gestures…) in the admin's order.
- ✅ The pre-selected emojis for a new room are chosen by the admin too.

---

## 📳 اهتزازات مخصصة لكل إيموجي / Custom vibrations per emoji

**🇸🇦 عربي**
- 🎚️ أنماط الاهتزاز الثلاثة الثابتة (ضحك/قلب/خوف) استُبدلت بنظام **أنماط مخصصة من السيرفر**.
- ⚡ الأدمن ينشئ أي نمط اهتزاز (توقيتات النبضات وقوّتها) ويربط أي إيموجي بأي نمط — **دون تحديث للتطبيق**.
- 💪 كل نبضة لها قوة: خفيفة / متوسطة / قوية / نقرة / عادية.
- 📴 الاهتزاز يعمل عند الإرسال وعند الاستقبال، ويتوقف فورًا عند مغادرة الغرفة.

**🇬🇧 English**
- 🎚️ The three hardcoded vibration patterns (laugh / heart / scared) were replaced by **server-driven custom patterns**.
- ⚡ The admin creates any vibration (pulse timings and strengths) and assigns any emoji to any pattern — **no app update needed**.
- 💪 Each pulse has a strength: light / medium / heavy / selection / normal.
- 📴 Vibration fires for both sent and received reactions, and stops instantly when you leave the room.

---

## 🔊 لوحة الأصوات (ميمز صوتية) / Soundboard (voice memes)

**🇸🇦 عربي**
- 🆕 زر جديد داخل الغرفة بجانب الإشارات المرجعية يفتح **لوحة أصوات** — مقاطع قصيرة (١–٢ ثانية).
- 📢 الضغط على أي مقطع يشغّله **على كل الأجهزة المتصلة في الغرفة فورًا**.
- 🥁 الضغط المتكرر السريع يعيد تشغيل المقطع من البداية — فيصنع تأثير التقطيع: **فه فه فه فاااااه**.
- 🎤 إضافة صوت جديد: **اضغط مطولًا للتسجيل** (حد أقصى ٤ ثوانٍ) أو **اختر ملفًا صوتيًا** من الجهاز.
- 🌍 المكتبة **مشتركة بين الجميع** — عندما يرفع أي شخص صوتًا، يظهر عند كل المستخدمين فورًا ويُنزَّل تلقائيًا في الخلفية.
- 🔁 الصوت **لا يمر عبر السوكت** — فقط رقم المقطع، والملف محفوظ في كاش الجهاز، لذا الضغط المتكرر شبه مجاني.
- ✨ يشعّ زر اللوحة عندما يشغّل أي شخص صوتًا في الغرفة.

**🇬🇧 English**
- 🆕 A new in-room button next to bookmarks opens a **soundboard** — short clips (1–2 seconds).
- 📢 Pressing a clip plays it **on every connected device in the room at once**.
- 🥁 Rapid re-pressing restarts the clip from the start — creating the stutter effect: **fh fh fh FAHHHH**.
- 🎤 Add a sound: **hold to record** (4-second cap) or **pick an audio file** from the device.
- 🌍 The library is **shared by everyone** — when anyone uploads a sound, it appears for all users instantly and downloads automatically in the background.
- 🔁 Audio **never travels over the socket** — only the clip id; the file is cached on-device, so rapid taps cost almost nothing.
- ✨ The board button pulses whenever anyone in the room fires a sound.

---

## 🗑️ إدارة أصوات الميمز من الإعدادات / Manage meme sounds from Settings

**🇸🇦 عربي**
- ⚙️ صفحة جديدة في الإعدادات تعرض **كل الأصوات** في المكتبة المشتركة: ما هو منزَّل، وحجمه الكلي.
- ▶️ الضغط على أي صوت هناك يشغّله **على جهازك فقط** (معاينة) — لا يُبث للغرفة.
- 🧹 زر **«مسح»** يحذف الأصوات المنزَّلة لتوفير المساحة — **دون فقدان أي شيء**: تبقى كل الأصوات في اللوحة، وأي صوت يُضغط لاحقًا يُنزَّل من جديد تلقائيًا.
- 🛡️ حذف صوت نهائيًا من المكتبة المشتركة صلاحية **للأدمن فقط** من لوحة التحكم.

**🇬🇧 English**
- ⚙️ A new Settings page lists **every sound** in the shared library: what's downloaded, and the total size.
- ▶️ Tapping a sound there plays it **on your device only** (preview) — it's never broadcast to a room.
- 🧹 A **"Clear"** button deletes the downloaded sounds to free space — **losing nothing**: every sound stays on the board, and any clip pressed later re-downloads automatically.
- 🛡️ Permanently deleting a sound from the shared library is **admin-only**, from the dashboard.
