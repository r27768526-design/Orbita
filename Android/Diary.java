package dev.study.orbit.diary;

import android.app.*;
import android.content.*;
import android.net.Uri;
import android.os.Bundle;
import android.view.*;
import android.webkit.*;
import android.widget.*;
import android.graphics.drawable.GradientDrawable;
import org.json.*;
import java.util.*;
import java.io.*;
import java.time.*;
import java.time.format.DateTimeFormatter;

public class Diary extends Activity {
    static final String FEED="https://www.gosuslugi.ru/school/feed";
    static final ZoneId MSK=ZoneId.of("Europe/Moscow");
    boolean light;
    void applyTheme(){
        try{light=new JSONObject(store.getString("prefs","{}")).optBoolean("light",false);}
        catch(JSONException ignored){light=false;}
        int bg=light?0xfff6f9ff:0xff06070b;
        if(!light){
            int base=prefs().optInt("base",0);
            if(base==1)bg=0xff000000;
            if(base==2)bg=0xff161616;
        }
        root.setBackgroundColor(bg);
        if(ui!=null)ui.setBackgroundColor(bg);
        Window window=getWindow();
        window.setStatusBarColor(bg);window.setNavigationBarColor(bg);
        int flags=View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR|View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR;
        View decor=window.getDecorView();
        int current=decor.getSystemUiVisibility();
        decor.setSystemUiVisibility(light?current|flags:current&~flags);
    }
    LinearLayout root;
    SharedPreferences store;
    int serial;
    WebView web;
    Button load;
    int dp(int x){return Math.round(x*getResources().getDisplayMetrics().density);}
    LinearLayout box(boolean row){
        LinearLayout l=new LinearLayout(this);
        l.setOrientation(row?0:1); l.setGravity(Gravity.CENTER_VERTICAL);return l;
    }
    void grow(LinearLayout l,View v){l.addView(v,new LinearLayout.LayoutParams(l.getOrientation()==0?0:-1,l.getOrientation()==0?-2:0,1));}
    // Keep navigation and the real host in native controls outside the portal.
    private void portalControl(LinearLayout bar,String glyph,String label,Runnable task){
        Button b=new Button(this);
        b.setAllCaps(false);b.setText(glyph);b.setTextSize(26);
        b.setContentDescription(label);b.setTextColor(light?0xff205ca6:0xff629efa);
        b.setPadding(0,0,0,0);b.setMinWidth(0);b.setMinimumWidth(0);
        b.setBackgroundColor(0);b.setOnClickListener(v->task.run());
        bar.addView(b,dp(48),dp(48));
    }
    private TextView portalHeader(){
        LinearLayout bar=box(true);bar.setPadding(dp(6),0,dp(6),0);
        portalControl(bar,"×","Закрыть",this::home);
        TextView host=new TextView(this);
        host.setText("www.gosuslugi.ru");host.setSingleLine(true);host.setTextSize(15);
        host.setGravity(Gravity.CENTER);host.setTypeface(android.graphics.Typeface.DEFAULT_BOLD);
        host.setTextColor(light?0xff101115:0xffffffff);
        host.setEllipsize(android.text.TextUtils.TruncateAt.START);grow(bar,host);
        portalControl(bar,"↻","Вернуться в ленту",()->web.loadUrl(FEED));
        root.addView(bar);return host;
    }
    private void portalFooter(){
        LinearLayout footer=box(true);
        footer.setGravity(Gravity.CENTER);footer.setPadding(dp(14),dp(10),dp(14),dp(10));
        footer.setBackgroundColor(light?0xffffffff:0xff1e2125);
        load=new Button(this);load.setAllCaps(false);load.setText("Загрузить");
        load.setTextSize(17);load.setTextColor(light?0xffffffff:0xff06070b);
        load.setPadding(dp(25),0,dp(25),0);
        GradientDrawable shape=new GradientDrawable();shape.setCornerRadius(dp(24));
        shape.setColor(light?0xff205ca6:0xff629efa);load.setBackground(shape);
        load.setOnClickListener(v->sync());
        footer.addView(load,ViewGroup.LayoutParams.WRAP_CONTENT,dp(46));
        root.addView(footer);
    }
    public void onCreate(Bundle b){
        super.onCreate(b);
        store=getSharedPreferences("diary",MODE_PRIVATE);
        root=box(false);applyTheme();
        root.setOnApplyWindowInsetsListener((v,i)->{v.setPadding(i.getSystemWindowInsetLeft(),i.getSystemWindowInsetTop(),i.getSystemWindowInsetRight(),i.getSystemWindowInsetBottom());return i;});
        setContentView(root);home();
        if(android.os.Build.VERSION.SDK_INT>=33)getOnBackInvokedDispatcher().registerOnBackInvokedCallback(
            android.window.OnBackInvokedDispatcher.PRIORITY_DEFAULT,this::onBackPressed);
    }
    WebView ui;
    boolean automatic,started;
    long checked;
    final java.util.concurrent.ExecutorService downloads=java.util.concurrent.Executors.newSingleThreadExecutor();
    void home(){
        serial++;automatic=false;mode="sync";root.removeAllViews();
        if(ui!=null&&ui.getParent() instanceof ViewGroup)((ViewGroup)ui.getParent()).removeView(ui);
        if(web!=null&&web.getParent() instanceof ViewGroup)((ViewGroup)web.getParent()).removeView(web);
        if(web!=null){web.stopLoading();web.destroy();web=null;}
        if(ui==null){
            ui=new WebView(this);
            applyTheme();
            WebSettings settings=ui.getSettings();
            settings.setJavaScriptEnabled(true);settings.setBlockNetworkLoads(true);
            settings.setAllowFileAccess(false);settings.setAllowContentAccess(false);
            ui.setWebViewClient(new WebViewClient(){
                public boolean shouldOverrideUrlLoading(WebView w,WebResourceRequest r){return true;}
                public void onPageFinished(WebView w,String url){populate();}
            });
            // The local UI cannot load network resources. Never install this bridge on the portal.
            ui.addJavascriptInterface(new Object(){
                @JavascriptInterface public void post(String cmd,String value){
                    root.post(()->{if(!isDestroyed())command(cmd,value);});
                }
            },"OrbitLocal");
            try{
                String html=asset("ui.html").replace("/* diary-style */",asset("ui.css"));
                if(light)html=html.replace("<html lang=\"ru\">","<html lang=\"ru\" class=\"light\">");
                ui.loadDataWithBaseURL("https://orbit.invalid/",html,"text/html","UTF-8",null);
            }catch(Exception e){toast("Ошибка интерфейса");}
        }else populate();
        grow(root,ui);
    }
    String mode="sync";
    JSONObject prefs(){
        try{return new JSONObject(store.getString("prefs","{}"));}catch(Exception e){return new JSONObject();}
    }
    boolean scripts(){return !mode.equals("api")&&!mode.equals("plan")&&prefs().optBoolean("scripts");}
    void removeLocal(boolean files){
        new AlertDialog.Builder(this, light?android.R.style.Theme_Material_Light_Dialog_Alert:android.R.style.Theme_Material_Dialog_Alert)
            .setMessage(files?"Удалить локальные копии вложений?":"Удалить журнал обновлений?")
            .setNegativeButton("Отмена",null).setPositiveButton("Удалить",(dialog,n)->{
                if(files){synchronized(this){generation++;Files.clean(this,true);}event("Копии вложений удалены");}
                else store.edit().remove("log").apply();
                populate();
            }).show();
    }
    void command(String cmd,String v){
        if(cmd.equals("feedback")){root.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK);return;}
        if(cmd.equals("stop")){
            if(web!=null){event("Обновление остановлено");home();}else toast("Обновление не запущено");
            return;
        }
        if(web!=null&&automatic){
            if(cmd.equals("portal")||cmd.equals("clear"))home();
            else if(Arrays.asList("sync","plan","next","week","api").contains(cmd)){toast("Обновление уже выполняется");return;}
        }else if(web!=null)return;
        switch(cmd){
            case "prefs":store.edit().putString(cmd,v).apply();applyTheme();break;
            case "done":store.edit().putString(cmd,v).apply();break;
            case "clear":clear();break;
            case "sync":case "plan":case "next":case "week":case "api":
                mode=cmd;if(store.contains("profile"))quick();else portal();break;
            case "purge":removeLocal(true);break;
            case "eraseLog":removeLocal(false);break;
            case "portal":mode="sync";portal();break;
            case "refreshLog":populate();break;
            case "report":
                startActivity(Intent.createChooser(new Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT,"Орбита Android 1.0 (7) · SDK "+android.os.Build.VERSION.SDK_INT+" · МСК\n"+android.text.TextUtils.join("\n",technicalLog())),"Отчёт"));break;
            case "file":open(v);break;
        }
    }
    void populate(){
        JSONObject d=new JSONObject();
        try{
            d.put("syncing",web!=null&&automatic);
            String[] copies=Files.dir(this).list((dir,name)->name.matches("[0-9a-f]{64}\\.[a-z0-9]+"));
            d.put("fileCount",copies==null?0:copies.length);
            for(Map.Entry<String,?> entry:store.getAll().entrySet()){
                String key=entry.getKey();
                if(key.equals("profile")){d.put(key,true);continue;}
                if(key.equals("log")){d.put(key,new JSONArray(technicalLog()));continue;}
                if(key.equals("status")){d.put(key,entry.getValue());continue;}
                if(!key.matches("tasks[0-9-]+|lessons[1-5]|results(year|[1-4])|prefs|done|grades"))continue;
                Object obj=new JSONTokener(entry.getValue().toString()).nextValue();
                if(key.startsWith("tasks"))strip((JSONObject)obj,false);
                d.put(key,obj);
            }
            ui.evaluateJavascript("init("+d+")",null);
        }catch(Exception e){toast("Не удалось прочитать данные");}
    }
    java.util.List<String> technicalLog(){
        java.util.List<String> rows=new java.util.ArrayList<>();
        try{
            JSONArray past=new JSONArray(store.getString("log","[]"));
            for(int i=0;i<Math.min(past.length(),60);i++){
                String entry=past.optString(i);
                if(TechnicalLog.accepts(entry))rows.add(entry);
            }
        }catch(Exception ignored){}
        return rows;
    }
    void event(String msg){
        try{
            String entry=LocalDateTime.now(MSK).format(DateTimeFormatter.ofPattern("dd.MM HH:mm",java.util.Locale.ROOT))+" · "+msg;
            if(!TechnicalLog.accepts(entry))return;
            JSONArray log=new JSONArray().put(entry);
            for(String old:technicalLog())if(log.length()<60)log.put(old);
            store.edit().putString("log",log.toString()).apply();
        }catch(Exception ignored){}
    }
    protected void onResume(){
        super.onResume();Files.clean(this,false);
        try{
            if(web==null&&store.contains("profile")&&new JSONObject(store.getString("prefs","{}")).optBoolean("auto",true)&&
                System.currentTimeMillis()-Math.max(checked,store.getLong("last",0))>=1200000)quick();
        }catch(Exception ignored){}
    }
    void quick(){
        checked=System.currentTimeMillis();automatic=true;portal();
        root.removeAllViews();
        grow(root,ui);
        if(scripts()){
            root.removeAllViews();
            FrameLayout layers=new FrameLayout(this);
            layers.addView(web);layers.addView(ui);grow(root,layers);
        }else root.addView(web,1,1);
        if(ui!=null)ui.evaluateJavascript("if(typeof setSyncing==='function')setSyncing(true)",null);
        WebView pending=web;
        root.postDelayed(()->{if(web==pending&&automatic)fail("Обновление не завершено. Открой Мою школу.");},scripts()?310000:60000);
    }
    final Map<String,String> links=new HashMap<>();
    void enqueue(String id,String url){
        boolean storage="edu.gosuslugi.ru".equals(Uri.parse(url).getHost());
        String cookie=storage?null:CookieManager.getInstance().getCookie(url);
        int gen=generation;
        downloads.execute(()->{if(gen==generation)download(id,url,cookie);});
    }
    void strip(JSONObject page,boolean fetch)throws Exception{
        JSONArray rows=page.getJSONArray("rows");
        for(int i=0;i<rows.length();i++){
            JSONObject row=rows.getJSONObject(i);
            JSONArray urls=row.optJSONArray("apiFiles");row.remove("apiFiles");
            if(urls==null||!fetch)continue;
            JSONArray ids=new JSONArray();
            for(int j=0;j<urls.length();j++){
                String url=urls.getString(j);Uri u=Uri.parse(url);
                if(!trusted(u)||url.length()>2048)continue;
                boolean storage="edu.gosuslugi.ru".equals(u.getHost())&&u.getPath().contains("storage");
                if(!storage&&(!u.getHost().matches("(www\\.)?gosuslugi\\.ru")||!u.getPath().startsWith("/api/myschool/")))continue;
                StringBuilder hash=new StringBuilder();
                for(byte b:java.security.MessageDigest.getInstance("SHA-256").digest(url.getBytes("UTF-8")))hash.append(String.format(Locale.ROOT,"%02x",b));
                String id=hash.toString();ids.put(id);
                links.put(id,url);
                if(prefs().optBoolean("autoFiles",true))enqueue(id,url);
            }
            row.put("files",ids);
        }
    }
    File cached(String id){
        File[] all=Files.dir(this).listFiles();
        if(all!=null)for(File f:all)if(f.getName().startsWith(id+".")&&System.currentTimeMillis()-f.lastModified()<Files.TTL)return f;
        return null;
    }
    volatile int generation;
    void download(String id,String url,String cookie){
        if(cached(id)!=null)return;
        int session=generation;
        File dir=Files.dir(this);dir.mkdirs();File tmp=new File(dir,id+"-part");
        javax.net.ssl.HttpsURLConnection c=null;
        try{
            c=(javax.net.ssl.HttpsURLConnection)new java.net.URL(url).openConnection();
            c.setInstanceFollowRedirects(false);c.setConnectTimeout(8000);c.setReadTimeout(12000);
            if(cookie!=null)c.setRequestProperty("Cookie",cookie);
            if(c.getResponseCode()!=200)return;
            String mime=c.getContentType().split(";")[0];
            String ext=MimeTypeMap.getSingleton().getExtensionFromMimeType(mime);
            if("jpeg".equals(ext))ext="jpg";
            if(ext==null||!ext.matches("pdf|jpg|png|docx?|pptx?|xlsx?|txt"))return;
            try(InputStream in=c.getInputStream();FileOutputStream out=new FileOutputStream(tmp)){
                byte[] buf=new byte[16384];int total=0,n;
                while((n=in.read(buf))!=-1){total+=n;if(total>20971520||session!=generation)return;out.write(buf,0,n);}
            }
            synchronized(this){if(session==generation&&tmp.length()>0)tmp.renameTo(new File(dir,id+"."+ext));}
        }catch(Exception ignored){}finally{tmp.delete();if(c!=null)c.disconnect();}
    }
    void open(String v){
        String id=v.replace("\"","");
        if(!id.matches("[0-9a-f]{64}"))return;
        File f=cached(id);if(f==null){
            String url=links.get(id);
            if(url==null){toast("Обнови дневник для получения ссылки на файл");return;}
            enqueue(id,url);toast("Загружаю файл…");
            downloads.execute(()->root.post(()->{if(!isDestroyed()&&cached(id)!=null)open(v);else toast("Файл недоступен. Проверь Мою школу.");}));return;
        }
        Uri u=Uri.parse("content://dev.study.orbit.diary.files/"+f.getName());
        try{startActivity(new Intent(Intent.ACTION_VIEW).setDataAndType(u,getContentResolver().getType(u)).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION));}
        catch(Exception e){toast("Нет приложения для просмотра файла");}
    }
    void clear(){
        new AlertDialog.Builder(this, light?android.R.style.Theme_Material_Light_Dialog_Alert:android.R.style.Theme_Material_Dialog_Alert).setMessage("Удалить дневник и сеанс входа на этом устройстве?")
        .setNegativeButton("Отмена",null).setPositiveButton("Удалить",(d,n)->{
            synchronized(this){generation++;Files.clean(this,true);}
            links.clear();String prefs=store.getString("prefs","{}");store.edit().clear().putString("prefs",prefs).apply();WebStorage.getInstance().deleteAllData();
            CookieManager.getInstance().removeAllCookies(ok->home());
        }).show();
    }
    void toast(String s){Toast.makeText(this,s,Toast.LENGTH_LONG).show();}
    boolean trusted(Uri u){
        String h=u.getHost();return "https".equals(u.getScheme())&&h!=null&&(h.equals("gosuslugi.ru")||h.endsWith(".gosuslugi.ru"))&&u.getUserInfo()==null&&(u.getPort()==-1||u.getPort()==443);
    }
    void portal(){
        started=false;event(automatic?"Проверка API":"Открыт дневник");root.removeAllViews();
        TextView host=portalHeader();
        web=new WebView(this);grow(root,web);portalFooter();
        WebSettings s=web.getSettings();s.setJavaScriptEnabled(true);s.setDomStorageEnabled(true);
        s.setAllowFileAccess(false);s.setAllowContentAccess(false);s.setMixedContentMode(WebSettings.MIXED_CONTENT_NEVER_ALLOW);
        web.setWebViewClient(new WebViewClient(){
            public boolean shouldOverrideUrlLoading(WebView w,WebResourceRequest r){return r.isForMainFrame()&&!trusted(r.getUrl());}
            public void onPageStarted(WebView w,String url,android.graphics.Bitmap icon){
                if(w!=web)return;serial++;load.setEnabled(true);load.setText("Загрузить");host.setText(Uri.parse(url).getHost());
            }
            public void onReceivedError(WebView w,WebResourceRequest req,WebResourceError error){
                if(w!=web||!req.isForMainFrame())return;
                event("Сеть · код "+error.getErrorCode());
                if(automatic)w.post(()->{if(web==w&&automatic)fail("Дневник недоступен. Сохранённые данные на месте.");});
                else toast("Нет соединения. Для повтора нажми ↻.");
            }
            public void onPageFinished(WebView w,String url){CookieManager.getInstance().flush();
                if(w==web&&automatic&&!started){
                    if(!url.startsWith("https://www.gosuslugi.ru/school/")&&!url.startsWith("https://gosuslugi.ru/school/")){fail("Проверь вход в Моей школе");return;}
                    started=true;w.postDelayed(()->{if(web==w&&automatic)sync();},1000);
                }}
        });web.loadUrl(FEED);
    }
    String asset(String name)throws IOException{
        try(InputStream f=getAssets().open(name);ByteArrayOutputStream buf=new ByteArrayOutputStream()){
            byte[] b=new byte[8192];int n;while((n=f.read(b))>0)buf.write(b,0,n);return buf.toString("UTF-8");
        }
    }
    static final String SAFE="['https://www.gosuslugi.ru','https://gosuslugi.ru'].includes(location.origin)&&location.pathname.startsWith('/school/')";
    void sync(){
        try{
            JSONArray days=new JSONArray();for(int i=1;i<=5;i++)if(store.contains("lessons"+i))days.put(i);
            JSONObject options=new JSONObject();
            options.put("quiet",automatic).put("scripts",scripts()).put("api",prefs().optBoolean("api",true))
                .put("fast",prefs().optBoolean("fast",true)).put("planOnly",mode.equals("plan"))
                .put("weekOnly",mode.equals("next")||mode.equals("week")).put("nextOnly",mode.equals("next"));
            if(mode.equals("week")){
                LocalDate now=LocalDate.now(MSK);
                JSONArray dates=new JSONArray();
                for(int i=now.getDayOfWeek().getValue();i<=5;i++)dates.put(now.with(java.time.DayOfWeek.of(i)).toString());
                if(dates.length()>0)options.put("onlyDates",dates);else options.put("nextOnly",true);
            }
            String js="(()=>{if(!("+SAFE+"))return false;globalThis.orbitConfig="+options+";globalThis.orbitSavedDays="+days+";\n"+asset("core.js")+"\n;"+asset("sync.js")+"\n;return true})()";
            int id=++serial;load.setEnabled(false);load.setText("Загрузка…");
            web.evaluateJavascript(js,v->{if(serial!=id)return;if("true".equals(v))poll(id,0);else fail("Открой ленту дневника после входа");});
        }catch(Exception e){fail("Не удалось открыть модуль обновления");}
    }
    void fail(String s){
        event(s.startsWith("Проверь вход")||s.startsWith("Открой ленту")?"authRequired":
              s.startsWith("Открыт другой")?"profileMismatch":s.startsWith("Время ожидания")?"timeout":
              s.startsWith("Неполный")?"invalidReply":"syncError");if(automatic){home();toast(s);return;}load.setText("Загрузить");load.setEnabled(true);toast(s);}
    void poll(int id,int count){
        web.postDelayed(()->{
            if(serial!=id||web==null)return;
            web.evaluateJavascript("("+SAFE+")?window.orbitAndroidRead?.():null",v->{
                if(serial!=id)return;
                if(v==null||v.equals("null")){if(count<(scripts()?610:100))poll(id,count+1);else fail("Время ожидания истекло. Открой ленту заново.");return;}
                try{save(new JSONObject((String)new JSONTokener(v).nextValue()));}catch(Exception e){fail("Неполный ответ дневника");}
            });
        },500);
    }
    void save(JSONObject r)throws Exception{
        String profile=r.optString("profile");
        JSONArray events=r.optJSONArray("events");
        if(events!=null){
            StringBuilder details=new StringBuilder();
            for(int i=0;i<events.length();i++){
                JSONObject e=events.getJSONObject(i);
                String name=e.optString("name");
                if(name.matches("api(HTTP|Elapsed|Tasks|Plan|ProfileOK|Unauthorized|Format|Timeout|Network|MarksOK|AnnualOK|Fallback|Unverified|PendingLimit)")){
                    if(details.length()>0)details.append(" · ");
                    details.append(name);
                    if(name.equals("apiHTTP")||name.equals("apiElapsed"))details.append(" ").append(e.optInt("n",-1));
                }
            }
            if(details.length()>0)event(details.toString());
        }
        if(r.optBoolean("denied")||!profile.matches("[a-f0-9]{64}")){fail("Проверь вход и снова открой ленту");return;}
        if(!profile.equals(store.getString("profile",profile))){fail("Открыт другой профиль. Данные не изменены.");return;}
        SharedPreferences.Editor edit=store.edit();
        JSONArray pages=r.getJSONArray("pages"),annual=r.optJSONArray("annual");
        if(annual!=null)for(int i=0;i<annual.length();i++)pages.put(annual.getJSONObject(i));
        JSONArray incomplete=r.optJSONArray("incompleteAnnual");
        if(incomplete!=null)for(int i=0;i<incomplete.length();i++){
            JSONObject page=incomplete.getJSONObject(i);
            if(!store.contains("results"+page.optString("key")))pages.put(page);
        }
        int saved=0;
        for(int i=0;i<pages.length();i++){
            JSONObject page=pages.getJSONObject(i);String type=page.getString("kind"),key=page.getString("key");
            if(type.equals("lessons"))key=""+LocalDate.parse(key).getDayOfWeek().getValue();
            else if(type.equals("tasks"))LocalDate.parse(key);
            else if(!type.equals("results")||!key.matches("[1-4]|year"))continue;
            if(page.getJSONArray("rows").length()==0&&!page.optBoolean("confirmedEmpty"))continue;
            if(type.equals("tasks"))strip(page,true);
            edit.putString(type+key,page.toString());saved++;
        }
        JSONArray full=r.optJSONArray("grades");
        if(full!=null&&full.length()>0){edit.putString("grades",full.toString());saved++;}
        else {
            JSONArray old=new JSONArray(store.getString("grades","[]"));
            int initial=old.length();
            for(String field:new String[]{"incompleteGrades","subjects"}){
                JSONArray fresh=r.optJSONArray(field);if(fresh==null)continue;
                for(int i=0;i<fresh.length();i++){
                    JSONObject sub=fresh.getJSONObject(i);
                    boolean found=false;
                    for(int j=0;j<old.length();j++){
                        JSONObject prev=old.getJSONObject(j);
                        if(prev.getInt("period")==sub.getInt("period")&&prev.getString("title").equalsIgnoreCase(sub.getString("title"))){found=true;break;}
                    }
                    if(!found)old.put(sub);
                }
            }
            if(old.length()>initial){edit.putString("grades",old.toString());saved++;}
        }
        if(saved==0){fail("Нет новых данных. Попробуй снова открыть ленту.");return;}
        String status=(r.optBoolean("partial")||annual==null||!r.has("grades")?"Частичное обновление":"Получены данные")+" · "+LocalDateTime.now(MSK).format(DateTimeFormatter.ofPattern("dd.MM HH:mm"));
        event((r.optBoolean("partial")||annual==null||!r.has("grades")?"syncPartial":"syncComplete")+(r.optBoolean("web")?" Web":" API"));
        if(mode.equals("sync")||mode.equals("api"))edit.putLong("last",System.currentTimeMillis());
        edit.putString("profile",profile).putString("status",status).apply();home();toast(status);
    }
    public void onBackPressed(){
        if(web!=null&&!automatic){home();return;}
        if(ui==null)return;
        ui.evaluateJavascript("typeof handleBack==='function' && handleBack()",v->{
            if(!"true".equals(v)&&!isDestroyed()) {
                if(web!=null)home();else finish();
            }
        });
    }
    protected void onDestroy(){serial++;downloads.shutdownNow();if(ui!=null)ui.destroy();if(web!=null)web.destroy();super.onDestroy();}
}
