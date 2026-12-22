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
    private Map<String,Uri> list() throws IOException { return list(null); }
    private Map<String,Uri> list(String recoveryToken) throws IOException {
        Map<String,Uri> files=new TreeMap<>();
        Uri children=DocumentsContract.buildChildDocumentsUriUsingTree(tree,id);
        try(Cursor rows=resolver.query(children,new String[]{COLUMN_DOCUMENT_ID,COLUMN_DISPLAY_NAME},null,null,null)){
            check(rows!=null && !rows.getExtras().getBoolean(DocumentsContract.EXTRA_LOADING));
            while(rows.moveToNext()){
                String filename=rows.getString(1);
                if(filename==null || (!filename.matches("PlayLog-[A-F0-9-]{36}\\.json")
                    && (recoveryToken==null || !filename.equals(recoveryToken+".previous"))))continue;
                check(files.size()<(recoveryToken==null?128:129) && !files.containsKey(filename));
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
    private String stamp(Uri file) throws Exception {
        return file==null?null:digest(read(file));
    }
    private void finish(String key,String receiptKey,String stamp) throws IOException {
        SharedPreferences.Editor edit=prefs.edit().remove(receiptKey);
        if(stamp==null)edit.remove(key);else edit.putString(key,stamp);
        check(edit.commit());
    }
    private void recover(String key,String receiptKey,String filename) throws Exception {
        String saved=prefs.getString(receiptKey,null);
        if(saved==null)return;
        JSONObject receipt=new JSONObject(saved);
        String token=receipt.getString("token");
        check(UUID.fromString(token).toString().equals(token) && receipt.has("prior"));
        String prior=receipt.isNull("prior")?null:receipt.getString("prior");
        String next=receipt.getString("next");
        Map<String,Uri> files=list(token);
        Uri current=files.get(filename), backup=files.get(token+".previous");
        String actual=stamp(current), previous=stamp(backup);
        switch(FolderRecovery.decide(prior,next,actual,previous)){
            case ACCEPT:
                finish(key,receiptKey,next);
                break;
            case RESTART:
                finish(key,receiptKey,prior);
                break;
            case RESTORE:
                // The provider may expose a stale directory. Stop if verification fails.
                check(!list(token).containsKey(filename) && prior.equals(stamp(backup)));
                Uri restored=DocumentsContract.renameDocument(resolver,backup,filename);
                check(restored!=null && restored.equals(list(token).get(filename)) && prior.equals(stamp(restored)));
                finish(key,receiptKey,prior);
                break;
            default:
                throw new IOException("Previous sync could not be verified; keep all files");
        }
        // Interrupted staging files are intentionally left for manual recovery.
    }
    String[] sync(String text) throws Exception {
        byte[] bytes=text.getBytes(StandardCharsets.UTF_8);
        check(bytes.length<=LIMIT);
        String filename=name(new JSONObject(text).getString("device"));
        String key="last:"+tree+":"+filename, receiptKey=key+":pending";
        recover(key,receiptKey,filename);
        Map<String,Uri> files=list();
        Uri current=files.remove(filename);
        String stamp=digest(bytes);
        String prior=stamp(current);
        if(!stamp.equals(prior)){
            // Replace only our own last verified bytes. Never truncate a provider file in place.
            // If a previously verified file disappeared, wait instead of recreating it.
            String last=prefs.getString(key,null);
            check(Objects.equals(prior,last));
            String token=UUID.randomUUID().toString();
            Uri pending=DocumentsContract.createDocument(resolver,root,"application/octet-stream",token+".pending");
            check(pending!=null && !pending.equals(current));
            try(OutputStream out=resolver.openOutputStream(pending,"wt")){
                check(out!=null);
                out.write(bytes);
            }
            check(Arrays.equals(bytes,read(pending)));
            check(Objects.equals(prior,stamp(list().get(filename))));
            JSONObject receipt=new JSONObject().put("token",token)
                .put("prior",prior==null?JSONObject.NULL:prior).put("next",stamp);
            // Persist before the first rename, so process death cannot lose the rollback location.
            check(prefs.edit().putString(receiptKey,receipt.toString()).commit());
            Uri backup=null;
            if(current!=null){
                check(prior.equals(stamp(current)));
                backup=DocumentsContract.renameDocument(resolver,current,token+".previous");
                check(backup!=null && backup.equals(list(token).get(token+".previous")) && prior.equals(stamp(backup)));
            }
            check(!list().containsKey(filename));
            Uri published=DocumentsContract.renameDocument(resolver,pending,filename);
            check(published!=null && published.equals(list().get(filename)) && Arrays.equals(bytes,read(published)));
            finish(key,receiptKey,stamp);
            // Only clean a verified backup after the durable receipt is complete.
            try{
                if(backup!=null && prior.equals(stamp(backup)))DocumentsContract.deleteDocument(resolver,backup);
            } catch(Exception ignored) { /* Keep the old file if the provider is unavailable. */ }
        } else if(!stamp.equals(prefs.getString(key,""))){
            check(prefs.edit().putString(key,stamp).commit());
        }
        return files.keySet().toArray(new String[0]);
    }
}
