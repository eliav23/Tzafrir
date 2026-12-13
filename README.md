# צפריר: איך מעלים לאוויר ומשחקים עם כל החבר'ה

## שלב 1: הטבלה המשותפת (Supabase, חינם, 5 דקות)
1. נכנסים ל-supabase.com > Start your project > נרשמים עם GitHub או גוגל.
2. New project > שם: tsafrir > סיסמה כלשהי > אזור: Frankfurt (הכי קרוב) > Create.
3. בתפריט השמאלי: SQL Editor > מדביקים את כל התוכן של supabase.sql > Run.
4. Project Settings > API: מעתיקים את Project URL ואת המפתח anon public.
5. פותחים את config.js ומדביקים אותם בין המרכאות:
   window.TZ_CONFIG={supabaseUrl:'https://xxxx.supabase.co',supabaseKey:'eyJ...'};

## שלב 2: העלאה לאתר (GitHub Pages, חינם)
1. נרשמים ב-github.com.
2. למעלה מימין: + > New repository > שם: tsafrir > Public > Create.
3. "uploading an existing file" > גוררים את כל הקבצים מהתיקייה (לא את התיקייה עצמה) > Commit changes.
4. Settings > Pages > Branch: main > תיקייה: / (root) > Save.
5. אחרי 1–2 דקות האתר באוויר: https://<שם-המשתמש-שלך>.github.io/tsafrir/

## שלב 3: לשלוח לחבר'ה
שולחים את הקישור בקבוצת הוואטסאפ. כל אחד נכנס, בוחר כינוי, ומשחק.

## שלב 4: להוסיף למסך הבית
- אייפון: פותחים את הקישור בספארי > כפתור השיתוף > "הוספה למסך הבית".
- אנדרואיד: בכרום יופיע במשחק כפתור "להוסיף עכשיו", או: תפריט ⋮ > "הוספה למסך הבית" / "התקנת אפליקציה".
אחרי זה צפריר נפתח כמו אפליקציה, במסך מלא ובלי שורת כתובת.

## עדכונים
כשמקבלים גרסה חדשה: GitHub > הריפו > Add file > Upload files > גוררים את הקבצים החדשים > Commit.
לא להעלות מחדש את config.js, כדי לא למחוק את ההגדרות.
