package app.darkspace.playlog.preview;

import android.content.*;
import android.database.Cursor;
import android.net.Uri;
import android.provider.DocumentsContract;
import static android.provider.DocumentsContract.Document.*;
import java.io.*;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.*;
import org.json.JSONObject;

/** Blocking operations, used only on the activity's serial worker. */
final class FolderStore {
    static final int FLAGS=Intent.FLAG_GRANT_READ_URI_PERMISSION|Intent.FLAG_GRANT_WRITE_URI_PERMISSION;
    private static final int LIMIT=24000000;
    private final ContentResolver resolver;
    private final SharedPreferences prefs;
    private final Uri tree,root;
    private final String id;
    FolderStore(Context context, Uri tree) {
        this.tree=tree;
        id=DocumentsContract.getTreeDocumentId(tree);
        root=DocumentsContract.buildDocumentUriUsingTree(tree,id);
        resolver=context.getContentResolver();
        prefs=context.getSharedPreferences("mobile",Context.MODE_PRIVATE);
    }
    private static void check(boolean ok) throws IOException {
        if(!ok) throw new IOException("Folder not ready");
    }
    private static String name(String device) throws IOException {
        check(UUID.fromString(device).toString().toUpperCase(Locale.ROOT).equals(device));
        return "PlayLog-"+device+".json";
    }
    private Map<String,Uri> list() throws IOException {
        Map<String,Uri> files=new TreeMap<>();
        Uri children=DocumentsContract.buildChildDocumentsUriUsingTree(tree,id);
        try(Cursor rows=resolver.query(children,new String[]{COLUMN_DOCUMENT_ID,COLUMN_DISPLAY_NAME},null,null,null)){
            check(rows!=null && !rows.getExtras().getBoolean(DocumentsContract.EXTRA_LOADING));
            while(rows.moveToNext()){
                String filename=rows.getString(1);
                if(filename==null||!filename.matches("PlayLog-[A-F0-9-]{36}\\.json"))continue;
                check(files.size()<128 && !files.containsKey(filename));
                files.put(filename,DocumentsContract.buildDocumentUriUsingTree(tree,rows.getString(0)));
            }
        }
        return files;
    }
    private byte[] read(Uri file) throws IOException {
        try(InputStream in=resolver.openInputStream(file); ByteArrayOutputStream data=new ByteArrayOutputStream()){
            check(in!=null);
            byte[] buf=new byte[16384];
            for(int n;(n=in.read(buf))!=-1;){
                check(data.size()+n<=LIMIT);
                data.write(buf,0,n);
            }
            return data.toByteArray();
        }
    }
    private static String digest(byte[] bytes) throws Exception {
        return android.util.Base64.encodeToString(MessageDigest.getInstance("SHA-256").digest(bytes),android.util.Base64.NO_WRAP);
    }
    String receive(String filename) throws Exception {
        Uri file=list().get(filename);
        check(file!=null);
        byte[] bytes=read(file);
        String text=new String(bytes,StandardCharsets.UTF_8);
        check(Arrays.equals(bytes,text.getBytes(StandardCharsets.UTF_8)));
        check(name(new JSONObject(text).getString("device")).equals(filename));
        return text;
    }
    String[] sync(String text) throws Exception {
        byte[] bytes=text.getBytes(StandardCharsets.UTF_8);
        check(bytes.length<=LIMIT);
        String filename=name(new JSONObject(text).getString("device"));
        String key="last:"+tree+":"+filename;
        Map<String,Uri> files=list();
        Uri current=files.remove(filename);
        String stamp=digest(bytes);
        String prior=current==null?null:digest(read(current));
        if(!stamp.equals(prior)){
            // Replace only our own last verified bytes. Never truncate a provider file in place.
            check(current==null||prior.equals(prefs.getString(key,"")));
            String token=UUID.randomUUID().toString();
            Uri pending=DocumentsContract.createDocument(resolver,root,"application/octet-stream",token+".pending");
            check(pending!=null && !pending.equals(current));
            try(OutputStream out=resolver.openOutputStream(pending,"wt")){
                check(out!=null);
                out.write(bytes);
            }
            check(Arrays.equals(bytes,read(pending)));
            Uri backup=null;
            if(current!=null){
                check(prior.equals(digest(read(current))));
                backup=DocumentsContract.renameDocument(resolver,current,token+".previous");
                check(backup!=null);
            }
            try{
                check(!list().containsKey(filename));
                Uri published=DocumentsContract.renameDocument(resolver,pending,filename);
                check(published!=null && published.equals(list().get(filename)) && Arrays.equals(bytes,read(published)));
            } catch(Exception e){
                if(backup!=null && !list().containsKey(filename))DocumentsContract.renameDocument(resolver,backup,filename);
                throw e;
            }
            check(prefs.edit().putString(key,stamp).commit());
            if(backup!=null && prior.equals(digest(read(backup))))DocumentsContract.deleteDocument(resolver,backup);
        } else if(!stamp.equals(prefs.getString(key,""))){
            check(prefs.edit().putString(key,stamp).commit());
        }
        return files.keySet().toArray(new String[0]);
    }
}
