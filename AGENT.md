# הוראות לסוכן: להעלות את צפריר לאוויר

המטרה: אתר סטטי ב-GitHub Pages + Supabase לטבלה, לקלאנים ולבדיקת תשובות עם Claude.
כל הקבצים בתיקייה הזאת. אין שלב build.

1. Supabase
   - ליצור פרויקט חדש (אזור Frankfurt).
   - להריץ את supabase.sql ב-SQL Editor (יוצר את הטבלאות scores ו-answers_log עם RLS).
   - ב-Project Settings > API לקחת את Project URL ואת anon public key.

2. בודק התשובות (Edge Function)
   - צריך מפתח API של Anthropic מ-console.anthropic.com. מומלץ להגדיר שם תקרת הוצאה חודשית.
   - עם Supabase CLI:
       supabase login
       supabase link --project-ref <project-ref>
       supabase secrets set ANTHROPIC_API_KEY=<המפתח>
       supabase functions deploy judge --no-verify-jwt
   - הכתובת של הפונקציה: https://<project-ref>.supabase.co/functions/v1/judge
   - בדיקה: curl -X POST <הכתובת> -H "content-type: application/json" -d '{"q":"משהו שעושה רעש חזק","a":"מכונת כביסה"}'
     צריך לחזור משהו כמו {"ok":true,...}

3. config.js
   - למלא supabaseUrl, supabaseKey ו-judgeUrl.

4. GitHub Pages
   - ריפו ציבורי בשם tsafrir, להעלות את כל הקבצים לשורש (כולל config.js, sw.js, manifest.webmanifest והאייקונים).
   - Settings > Pages > Deploy from branch > main > / (root).
   - הכתובת: https://<user>.github.io/tsafrir/

5. בדיקה אחרי העלאה
   - לפתוח את האתר בטלפון, לבחור כינוי, לשחק גיבוש יומי, ולוודא שהתוצאה מופיעה בטבלה.
   - לענות תשובה שלא במאגר ולוודא שמופיע "צפריר בודק את זה…".

הערה: מפתח ה-anon של Supabase הוא ציבורי מטבעו ומותר שיופיע ב-config.js. את מפתח ה-API של Anthropic אסור לשים בקבצי האתר, רק ב-secrets של Supabase.
