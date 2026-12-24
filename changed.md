
# 🎬 التغييرات

> ⚠️ **مهم قبل الإصدار:**
> - السيرفر: ارفع نسخة السيرفر الجديدة أولاً (لا توجد migration جديدة). بدونها لا يعمل نقل الجميع لغرفة أخرى، ولا منع تكرار الحلقات، ولا مفتاح "Moby on the phone".
> - "Moby on the phone" متوقف افتراضياً. شغّله من Admin → Settings.
> - حذف الفيديوهات القديمة يعمل افتراضياً (يبقى 5). غيّره من Admin → Settings → Uploads & downloads → "Videos kept in a room" (0 يبقي الكل).

## 🤖 Moby في كل الصفحات
- 🧭 **زر عائم:** زر Moby صغير فوق كل الصفحات، اسحبه لأي مكان ويبقى فيه.
- 🙈 يختفي قبل تسجيل الدخول، داخل الغرفة، في الفيديو بملء الشاشة، تحت أي قائمة، وأثناء الكتابة.
- 🎬 **داخل الغرفة:** "Ask Moby" في قائمة ⋮، و`@moby` في المحادثة.
- 👀 **يعرف الصفحة:** أين أنت وماذا يوجد فيها (أسماء وأعداد فقط).
- 🔑 **يعرف صلاحياتك:** دورك في المجموعة وصلاحياتك في الغرفة، فيعرض فقط ما تستطيع فعله.
- ❤️ **يعرف ذوقك:** من ما شاهدته ومن Favorites، عندما تسأله ماذا أشاهد.
- 💾 **إجابات محفوظة:** نفس السؤال يُجاب من الجوال بدون استهلاك الـ quota (7 أيام للمساعدة والبحث، يوم واحد لمحادثة الغرفة). تُحذف عند تسجيل الخروج.

## 📱 Moby on the phone (ML Kit)
- 🧠 الجوالات الحديثة التي فيها نموذج Gemini Nano: Moby يجيب من الجوال نفسه، مجاناً وبدون quota.
- 📵 الجوال الضعيف أو الذي لا يملك النموذج: يستمر على Gemini عبر الإنترنت كما هو.
- 🔁 إذا فشل نموذج الجوال أو أعطى إجابة غير صالحة، يُسأل Gemini عبر الإنترنت تلقائياً.
- 📶 الجوال القادر ينزّل النموذج مرة واحدة على Wi-Fi فقط.
- ⚙️ **Settings → "Moby on this phone":** يعرض Off أو Not on this phone أو Getting the model أو Ready.
- 🎛️ التشغيل والإيقاف من Admin → Settings → "Moby on the phone"، ويقرأه التطبيق عند الفتح.

## ⏭️ الحلقة التالية تلقائياً
- ⬇️ قبل نهاية آخر حلقة بـ 10 دقائق ينزّل Moby الحلقة التالية بالجودة المحفوظة ويكتب ذلك في المحادثة.
- ⏱️ عند النهاية يظهر عدّ تنازلي ثم تنتقل الغرفة للحلقة التالية وتستمر بالتشغيل. يمكنك الإلغاء.
- 🚫 **بدون تكرار:** السيرفر يقبل تنزيلاً واحداً لكل حلقة ويرفض حلقة موجودة في الغرفة.
- 🎚️ **الجودة المحفوظة:** تُحفظ عند اختيارك من نافذة "الحلقة التالية"، أو اكتب `@moby quality 720` (1080، 720، 480، 240)، و`@moby quality off` للإيقاف.
- ✋ التنزيل اليدوي ما زال يسأل عن الجودة كما كان.
- 🧹 **حذف القديم:** عند إضافة فيديو والغرفة فيها أكثر من 5، تُحذف الأقدم (قبل الفيديو الحالي فقط) ويذكرها Moby.

## 🎬 داخل الغرفة
- 🤖 زر وجه Moby بجانب حقل المحادثة: يكتب `@moby ` ويفتح لوحة المفاتيح.
- 📜 Moby يقرأ آخر 12 رسالة في المحادثة (كانت 6).
- 🚚 **Take everyone to another room:** صلاحية جديدة (متوقفة افتراضياً، وصاحب الغرفة يملكها دائماً). من قائمة ⋮ اختر غرفة من نفس المجموعة (بدون كلمة سر) وينتقل الجميع إليها.
- 🏷️ في الوضع الأفقي: اسم الحلقة بجانب اسم الغرفة مثل `Breaking Bad · S1E1 · (Pilot)`، والضغط عليه يفتح قائمة الحلقات.

---

# 🎬 Changes

> ⚠️ **Important before release:**
> - Server: upload the new server build first (no new migration). Without it, taking everyone to another room, the duplicate-episode protection and the "Moby on the phone" switch do not work.
> - "Moby on the phone" is off by default. Turn it on in Admin → Settings.
> - Removing old videos is on by default (5 are kept). Change it in Admin → Settings → Uploads & downloads → "Videos kept in a room" (0 keeps all).

## 🤖 Moby on every page
- 🧭 **Floating button:** a small Moby button over every page; drag it anywhere and it stays there.
- 🙈 It hides before sign-in, inside a room, on the fullscreen video, under any menu, and while you type.
- 🎬 **Inside a room:** "Ask Moby" in the ⋮ menu, and `@moby` in the chat.
- 👀 **Knows the page:** where you are and what is on it (names and counts only).
- 🔑 **Knows your privileges:** your role in the group and your room privileges, so it only offers what you can do.
- ❤️ **Knows your taste:** from what you watched and your Favorites, when you ask what to watch.
- 💾 **Saved answers:** the same question is answered from the phone without using the quota (7 days for help and search, one day for room chat). Removed at sign-out.

## 📱 Moby on the phone (ML Kit)
- 🧠 Newer phones that have the Gemini Nano model: Moby answers on the phone itself, free and with no quota.
- 📵 A weak phone, or one without the model, keeps using online Gemini as before.
- 🔁 If the phone's model fails or gives an unusable answer, online Gemini is asked automatically.
- 📶 A capable phone downloads the model once, on Wi-Fi only.
- ⚙️ **Settings → "Moby on this phone":** shows Off, Not on this phone, Getting the model, or Ready.
- 🎛️ Turned on and off in Admin → Settings → "Moby on the phone"; the app reads it when it opens.

## ⏭️ Auto next episode
- ⬇️ With 10 minutes left on the last episode, Moby downloads the next one in the saved quality and says so in the chat.
- ⏱️ At the end a countdown shows, then the room moves to the next episode and keeps playing. You can cancel.
- 🚫 **No duplicates:** the server accepts one download per episode and refuses an episode the room already has.
- 🎚️ **Saved quality:** saved when you pick one in the "next episode" window, or write `@moby quality 720` (1080, 720, 480, 240), and `@moby quality off` to stop.
- ✋ A manual download still asks for the quality as before.
- 🧹 **Old videos removed:** when a video is added and the room has more than 5, the oldest ones (only those before the current video) are deleted and Moby names them.

## 🎬 Inside a room
- 🤖 A Moby face button beside the chat box: it writes `@moby ` and opens the keyboard.
- 📜 Moby reads the last 12 chat messages (it was 6).
- 🚚 **Take everyone to another room:** a new privilege (off by default; the room's creator always has it). From the ⋮ menu pick a room of the same group (no password rooms) and everyone moves to it.
- 🏷️ In landscape: the episode beside the room name, like `Breaking Bad · S1E1 · (Pilot)`; tapping it opens the episodes list.
