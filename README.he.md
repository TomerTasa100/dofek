<p align="center"><img src="docs/images/he/banner.png" alt="דופק: הדופק של המק, וכל שרשור של Claude שמחכה לכם"></p>

<p align="center"><a href="README.md">English</a> &nbsp;·&nbsp; <b>עברית</b></p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-15%2B-56AEEB?style=flat-square&labelColor=26262a" alt="macOS 15 or later">
  <img src="https://img.shields.io/badge/Swift-AppKit-E08A6A?style=flat-square&labelColor=26262a" alt="Swift and AppKit">
  <img src="https://img.shields.io/badge/dependencies-none-A08FF5?style=flat-square&labelColor=26262a" alt="No dependencies">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-4CC38A?style=flat-square&labelColor=26262a" alt="MIT license"></a>
</p>

<p align="center" dir="rtl"><b>דופק</b> הוא ווידג'ט קטן למק, שנכתב כולו ב-Swift.<br>הוא מראה כמה המחשב מתאמץ, מה השארתם פתוח, ואיזה שרשור של Claude מחכה לכם.</p>

<p align="center" dir="rtl">
  <a href="#user-content-widget">הווידג'ט</a> &nbsp;·&nbsp; <a href="#user-content-strip">הסרגל</a> &nbsp;·&nbsp; <a href="#user-content-build">התקנה</a> &nbsp;·&nbsp; <a href="#user-content-privacy">פרטיות</a> &nbsp;·&nbsp; <a href="#user-content-picker">בחירת מודל</a> &nbsp;·&nbsp; <a href="#user-content-inside">מבט פנימה</a>
</p>

<p align="center"><img src="docs/images/he/macbook.png" alt="מסך הבית של MacBook עם שני החלקים של דופק: הווידג'ט על שולחן העבודה, וסרגל העיגולים בקצה המסך"></p>

<div dir="rtl">

<table>
<tr>
<td width="33%" valign="top"><b>לראות את העומס</b><br><br>מעבד, זיכרון, דיסק, חום וסוללה, לפי מי שמשתמש בהם: Claude, מודלים מקומיים, Docker וכל השאר.</td>
<td width="33%" valign="top"><b>לסגור מה ששכחתם</b><br><br>שרתים, קונטיינרים ומנהרות, מסודרים לפי פרויקט, עם הזמן שכל אחד כבר פתוח. סוגרים בלחיצה.</td>
<td width="33%" valign="top"><b>לדעת מי מחכה לכם</b><br><br>עיגול לכל פרויקט וסשן של Claude, עם סימן כשיש בו שאלה, משימה או משהו לקרוא.</td>
</tr>
</table>

<a name="widget"></a>

## הווידג'ט

<p align="center"><picture><source media="(prefers-reduced-motion: reduce)" srcset="docs/images/he/demo-load-still.webp"><img src="docs/images/he/demo-load.webp" alt="הדגמה קצרה: הסמן עוצר על פס הזיכרון ונפתחת רשימה של מה שממלא אותו, ואז סוגרים מנהרה שנשכחה בשתי לחיצות"></picture></p>

<table>
<tr>
<td width="44%" valign="top"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/he/widget-dark.png"><img src="docs/images/he/widget-light.png" width="360" alt="הווידג'ט: עומס, זיכרון, דיסק, סוללה, פרויקטים פתוחים ומה שנסגר לאחרונה"></picture></td>
<td valign="top">

**עומס**<br>
מעבד, GPU, חום, סוללה, ומי שמרוקן אותה. כשאפליקציה אחת מעמיסה על ה-GPU, רואים את השם שלה.

**זיכרון ודיסק**<br>
מחולקים בין Claude, מודלים מקומיים, Docker וכל השאר. כשעוצרים עם הסמן על חלק, רואים מה יש בו. השורה מתחת לפס הזיכרון אומרת כמה הזיכרון באמת לחוץ, ונצבעת בכתום כש-macOS מעביר הרבה ממנו לדיסק.

**מודלים מקומיים**<br>
לכל מודל טעון ב-Ollama: הגודל שלו, אם הוא רץ על ה-GPU או חלקית על המעבד, ועד מתי הוא נשאר טעון.

**פתוח עכשיו**<br>
כל פרויקט עם השרתים, הקונטיינרים והמנהרות שלו, וכמה זמן הם פתוחים. לחיצה סוגרת, אחרי שאלה. סגירה בכוח היא תמיד לחיצה נפרדת.

**נסגר לאחרונה**<br>
אפשר להפעיל שוב קונטיינרים, או לפתוח את התיקייה.

**צבעים**<br>
כתום הוא משהו שפתוח יותר מיממה, או שמשתמש לפחות בחצי ליבה. אדום הוא מנהרה שפתוחה לאינטרנט.

**תזכורות**<br>
התראה על מנהרה שפתוחה יותר משעה, או על פרויקט שפתוח יותר מיממה.

</td>
</tr>
</table>

<a name="strip"></a>

## הסרגל

הסרגל מרחף בקצה המסך, עם עיגול לכל פרויקט וסשן של Claude. המספר בשורת התפריטים הוא כמה מהם מחכים לכם. לחיצה עליו מציגה או מסתירה את הסרגל, ואפשר לגרור את הסרגל לימין המסך, לשמאלו או למעלה.

<p align="center"><picture><source media="(prefers-reduced-motion: reduce)" srcset="docs/images/he/demo-ask-still.webp"><img src="docs/images/he/demo-ask.webp" alt="הדגמה קצרה: עיגול מקבל טבעת צהובה, ועצירה עליו עם הסמן מראה את השאלה עצמה"></picture></p>

### מה אומר כל סימן

</div>

<p align="center"><img src="docs/images/he/marks.png" alt="שמונה עיגולים והסימנים שלהם: שאלה, משימה, לא נקרא, עובד, אולי ישן, פתוח, בקשת מיזוג ושקט"></p>

<div dir="rtl">

<details>
<summary>אותו הדבר בטבלה</summary>

| סימן | משמעות |
| --- | --- |
| טבעת צהובה עם `?` | יש שאלה אליכם |
| טבעת צהובה עם חץ | יש משהו שרק אתם יכולים לעשות: להתחבר, להעלות, להריץ |
| מספר כחול | הודעות שלא קראתם |
| נקודה ירוקה | עובד עכשיו |
| נקודה אפורה חלולה | אולי ישן: שרשור בענן שעבד כשהאפליקציה של Claude בדקה לאחרונה, או פרויקט עם פעילות חדשה יותר. בכרטיס כתוב לאיזו שעה המידע נכון |
| טבעת מקווקוות | פתוח, ולא ידוע על שאלה |
| תג סגול | בקשת מיזוג פתוחה |
| בלי סימן | שקט |

</details>

### עוצרים עם הסמן על עיגול

<table>
<tr>
<td width="50%" align="center" valign="top"><b>פרויקט</b><br><sub>השרשורים שלו לפי מה שהם צריכים, והבקשה עצמה קודם. לחיצה על שורה פותחת אותה באפליקציה של Claude.</sub><br><br><picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/he/project-dark.png"><img src="docs/images/he/project-light.png" width="380" alt="הכרטיס של פרויקט אחד, והשרשורים בו לפי מה שהם צריכים"></picture></td>
<td width="50%" align="center" valign="top"><b>התור</b><br><sub>העיגול האפור אוסף את כל מה שמחכה, מכל הפרויקטים: לענות, לעשות, לקרוא.</sub><br><br><picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/he/queue-dark.png"><img src="docs/images/he/queue-light.png" width="380" alt="התור: כל מה שמחכה, מחולק ללענות, לעשות ולקרוא"></picture></td>
</tr>
</table>

### קודם כותבים, אחר כך בוחרים איפה

<p align="center"><picture><source media="(prefers-reduced-motion: reduce)" srcset="docs/images/he/demo-write-still.webp"><img src="docs/images/he/demo-write.webp" alt="הדגמה קצרה: כותבים פרומפט, דופק מציע את הפרויקט שהוא שייך אליו, ולחיצה פותחת אותו ב-Claude"></picture></p>

<table>
<tr>
<td width="46%" valign="top"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/he/prompt-dark.png"><img src="docs/images/he/prompt-light.png" width="360" alt="חלון הפרומפט החדש, עם פרויקט מוצע"></picture></td>
<td valign="top">

**פרומפט חדש**<br>
דופק מציע לאן הטקסט שייך: פרויקט, שרשור או שיחה חדשה. הוא פותח את המקום ב-Claude, ואף פעם לא שולח במקומכם.

**סידור**<br>
לחיצה ימנית פותחת מצב עריכה: שינוי סדר, הסתרה, שינוי שם, צבע וסמל.

**בדיקה עצמית**<br>
אם עדכון של Claude משנה את הקבצים ודופק לא מצליח לקרוא אותם, הסרגל אומר את זה במקום להיראות רגוע.

</td>
</tr>
</table>

<p align="center"><sub>הממשק שבתמונות צויר על ידי האפליקציה עצמה, עם נתונים מומצאים. ה-MacBook שמסביב הוא איור.</sub></p>

<a name="build"></a>

## התקנה

צריך מק עם שבב של Apple, ‏macOS 15 ומעלה, ו-Xcode עם ה-SDK של macOS 26 ומעלה. רקע הזכוכית מופיע החל מ-macOS 26, ובגרסאות קודמות יש טשטוש רגיל.

<div dir="ltr">

```bash
git clone -b hebrew https://github.com/TomerTasa100/dofek.git
cd dofek
./build.sh
open Dofek.app
```

</div>

אין פרויקט של Xcode ואין תלויות: הקובץ <code dir="ltr">build.sh</code> מהדר את <code dir="ltr">Sources/&#42;.swift</code> וחותם את האפליקציה בשביל המק שלכם.

הפקודה הזאת מורידה את הגרסה עם הממשק בעברית, שנמצאת בענף <code dir="ltr">hebrew</code>. מי שמעדיפים ממשק באנגלית מורידים בלי <code dir="ltr">-b hebrew</code>. דופק מבדיל בין שאלה למשימה לפי מילים בשפת הממשק, אז כדאי לבחור את השפה שבה אתם כותבים עם Claude.

בהפעלה הראשונה דופק מוסיף את עצמו לפריטי הכניסה של המק. כדי לשנות את זה, לוחצים לחיצה ימנית על הווידג'ט ומכבים את **הפעלה עם הדלקת המק**. כדי להסיר את דופק, מכבים את האפשרות הזאת, בוחרים באותו תפריט **סגירת הווידג'ט** ומוחקים את התיקייה.

<a name="privacy"></a>

## פרטיות: מה הוא קורא, ומה יוצא מהמק

</div>

<p align="center"><img src="docs/images/he/data.png" alt="דופק קורא מוני מערכת, את Docker ו-Ollama ואת הקבצים של Claude, הכול על המק. רק פרומפט חדש יוצא, אל Claude, כדי להציע לאן הוא שייך"></p>

<div dir="rtl">

לדופק אין שרת, אין חשבון ואין איסוף נתונים. הוא כן קורא הרבה, אז הנה הכול:

- **מוני מערכת:** תהליכים, זיכרון, אנרגיה, דיסק ופורטים פתוחים, ישירות מ-macOS.
- **שירותי Docker ו-Ollama:** דרך השקע המקומי של Docker והפורט המקומי של Ollama.
- **הקבצים של Claude, לקריאה בלבד:** רישומי הסשנים ב-<code dir="ltr">&#126;/.claude/sessions</code> וב-<code dir="ltr">&#126;/Library/Application Support/Claude/claude-code-sessions</code>, התמלילים של סשנים פתוחים ב-<code dir="ltr">&#126;/.claude/projects</code>, ואחסון הדפים של האפליקציה (`IndexedDB` ו-<code dir="ltr">Local Storage</code>), בשביל השמות והמצבים של פרויקטים, שרשורים ושיחות.

**יכולת אחת שולחת משהו החוצה.** כשכותבים ב"פרומפט חדש", דופק שואל מודל קטן של Claude לאן הפרומפט שייך, דרך הפקודה `claude` והחשבון שלכם. הוא שולח את מה שכתבתם, ואת שמות הפרויקטים והשרשורים עם שורה קצרה על כל אחד. זה משתמש במעט מהמכסה שלכם. בלי הפקודה `claude` שום דבר לא נשלח, ובוחרים את המקום ידנית.

**מה הוא כותב:** את ההגדרות שלו, ואת התיקייה <code dir="ltr">&#126;/.claude/dofek</code> אם משתמשים בבחירת המודל.

**הרשאות:** התראות, ואם רוצים גם גישה מלאה לדיסק, רק כדי להראות את גודל הפח. כל השאר עובד בלעדיה.

> הקבצים של Claude הם פנימיים ולא מתועדים. עדכון של האפליקציה עלול לשבור את הסרגל עד שהקוד יותאם. זה פרויקט עצמאי, ש-Anthropic לא יצרה ולא אישרה.

<a name="picker"></a>

## לא חובה: בחירת מודל ומאמץ

<table>
<tr>
<td width="46%" valign="top"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/he/picker-dark.png"><img src="docs/images/he/picker-light.png" width="360" alt="כרטיס של פרויקט עם כפתורים למודל ולמאמץ"></picture></td>
<td valign="top">

עם התוסף שבתיקייה [<code dir="ltr">mods/dofek-picks</code>](mods/dofek-picks), הכרטיסים מקבלים גם כפתורים שבוחרים מודל ומאמץ לפרויקט, לשרשור או לסשן שרץ על המק הזה. בלי התוסף הכפתורים לא מוצגים.

**שלב 1.** מעתיקים את התוסף:

<div dir="ltr">

```bash
mkdir -p ~/.claude/mods
cp -R mods/dofek-picks ~/.claude/mods/
```

</div>

**שלב 2.** בקובץ <code dir="ltr">&#126;/.claude/settings.json</code>, תחת `env`, מוסיפים את <code dir="ltr">&#126;/.claude/mods/dofek-picks</code> אל <code dir="ltr">CLAUDE_CODE_PLUGIN_DIRS</code>. בין תיקיות מפריד <code dir="ltr">:</code>, והתיקייה הזאת צריכה להיות אחרונה, כדי שבחירה ידנית תנצח.

**שלב 3.** מפעילים את דופק מחדש. סשנים שכבר היו פתוחים יפעלו לפי הבחירה רק אחרי שייטענו שוב.

כדי להסיר, מוציאים את התיקייה מהרשימה הזאת.

</td>
</tr>
</table>

<a name="inside"></a>

## מבט פנימה

<details>
<summary><b>קובצי המקור, ומה עושה כל אחד</b></summary>

| קובץ | מה הוא עושה |
| --- | --- |
| <code dir="ltr">Probe.swift</code> | קורא את מוני המערכת, בלי להריץ פקודות |
| <code dir="ltr">Collector.swift</code> | מחליט מה שייך ל-Claude, למודלים, ל-Docker ולכל פרויקט |
| <code dir="ltr">Closer.swift</code> | סוגר ומפעיל |
| <code dir="ltr">WidgetView.swift</code>, <code dir="ltr">Detail.swift</code> | מציירים את הווידג'ט ואת כרטיסי הפירוט |
| <code dir="ltr">Notifier.swift</code> | תזכורות על מה שנשכח |
| <code dir="ltr">Talks.swift</code> | קורא את הסשנים ומחליט מה כל אחד צריך |
| <code dir="ltr">Vault.swift</code> | קורא את אחסון הדפים של Claude: ‏LevelDB, ‏Snappy וערכי V8 |
| <code dir="ltr">Strip.swift</code>, <code dir="ltr">Tree.swift</code>, <code dir="ltr">Panels.swift</code> | הסרגל, הכרטיסים שלו והעריכה |
| <code dir="ltr">Looks.swift</code> | סמלים, צבעים, והסדר שנקבע ידנית |
| <code dir="ltr">Compose.swift</code> | הפרומפט החדש והמקום המוצע |
| <code dir="ltr">Picks.swift</code> | בחירת המודל והמאמץ |

</details>

<details>
<summary><b>מתגים לבדיקת האפליקציה בלי לגעת בשולחן העבודה</b></summary>

<div dir="ltr">

```bash
app=Dofek.app/Contents/MacOS/Dofek
$app --talk-rules          # the rules of the strip, on invented sessions
$app --rules               # the rules of the reminders, without sending any
$app --model-rules         # what is said about a loaded model
$app --pick-rules          # the rules of the model picker
$app --compose-rules       # the rules of the new prompt
$app --demo /tmp/widget    # draws the widget with invented data
$app --made /tmp/strip     # draws the strip and its cards with invented sessions (English version only)
```

</div>

המתגים <code dir="ltr">&#45;&#45;dump</code>, <code dir="ltr">&#45;&#45;render</code>, <code dir="ltr">&#45;&#45;details</code>, <code dir="ltr">&#45;&#45;talks</code> ו-<code dir="ltr">&#45;&#45;talk-audit</code> מציגים את הפרויקטים והשיחות האמיתיים שלכם, אז כדאי להסתכל לפני ששולחים למישהו את מה שהם מדפיסים או מציירים. המתג <code dir="ltr">&#45;&#45;press</code> באמת סוגר דברים.

</details>

## רישיון

הקוד פתוח תחת רישיון [MIT](LICENSE).

</div>
