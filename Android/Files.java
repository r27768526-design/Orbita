package dev.study.orbit.diary;
import android.content.*;
import android.database.*;
import android.net.Uri;
import android.os.ParcelFileDescriptor;
import java.io.*;
public class Files extends ContentProvider {
    static final long TTL=7L*86400000;
    static File dir(Context c){return new File(c.getCacheDir(),"school");}
    static void clean(Context c,boolean all){
        File[] list=dir(c).listFiles();if(list!=null)for(File f:list)if(all||System.currentTimeMillis()-f.lastModified()>TTL)f.delete();
    }
    public boolean onCreate(){return true;}
    public String getType(Uri uri){return android.webkit.MimeTypeMap.getSingleton().getMimeTypeFromExtension(android.webkit.MimeTypeMap.getFileExtensionFromUrl(uri.toString()));}
    File file(Uri u){
        String n=u.getLastPathSegment();
        if(n==null||!n.matches("[a-f0-9]{64}\\.(pdf|jpg|png|docx?|pptx?|xlsx?|txt)"))return null;
        File f=new File(dir(getContext()),n);
        return f.isFile()&&System.currentTimeMillis()-f.lastModified()<TTL?f:null;
    }
    public ParcelFileDescriptor openFile(Uri u,String mode)throws FileNotFoundException{
        File f=file(u);if(f==null||!"r".equals(mode))throw new FileNotFoundException();
        return ParcelFileDescriptor.open(f,ParcelFileDescriptor.MODE_READ_ONLY);
    }
    public Cursor query(Uri u,String[] p,String a,String[] b,String s){
        File f=file(u);if(f==null)return null;
        MatrixCursor c=new MatrixCursor(new String[]{"_display_name","_size"});
        c.addRow(new Object[]{"Задание"+f.getName().substring(64),f.length()});return c;
    }
    public Uri insert(Uri u,ContentValues v){return null;}
    public int delete(Uri u,String a,String[] b){return 0;}
    public int update(Uri u,ContentValues v,String a,String[] b){return 0;}
}
