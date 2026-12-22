package app.darkspace.playlog.preview;

import android.app.Activity;
import android.content.Intent;
import android.net.Uri;
import android.os.Bundle;
import android.util.Base64;
import android.widget.LinearLayout;
import android.webkit.*;
import android.widget.Toast;
import java.io.*;
import java.util.Collections;

public final class MainActivity extends Activity {
    private static final String HOST = "appassets.androidplatform.net";
    private static final String HOME = "https://" + HOST + "/";
    private WebView web;
    private MobileControls controls;
    private ValueCallback<Uri[]> chooser;
    private byte[] export;

    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        web = new WebView(this);
        controls=new MobileControls(this,web);
        LinearLayout shell=new LinearLayout(this);
        shell.setOrientation(LinearLayout.VERTICAL);
        shell.addView(controls.toolbar());
        shell.addView(web,new LinearLayout.LayoutParams(-1,0,1));
        setContentView(shell);
        shell.setOnApplyWindowInsetsListener((v, insets) -> {
            v.setPadding(insets.getSystemWindowInsetLeft(), insets.getSystemWindowInsetTop(),
                         insets.getSystemWindowInsetRight(), insets.getSystemWindowInsetBottom());
            return insets.consumeSystemWindowInsets();
        });
        WebSettings settings = web.getSettings();
        settings.setJavaScriptEnabled(true);
        settings.setDomStorageEnabled(true);
        settings.setAllowFileAccess(false);
        settings.setAllowContentAccess(false);
        settings.setMixedContentMode(WebSettings.MIXED_CONTENT_NEVER_ALLOW);
        web.setWebViewClient(new WebViewClient() {
            @Override public void onPageStarted(WebView view,String url,android.graphics.Bitmap icon) {controls.loaded(false);}
            @Override public void onPageFinished(WebView view,String url) {controls.loaded(HOME.equals(url));}
            @Override public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest req) {
                Uri uri = req.getUrl();
                if (HOME.equals(uri.toString())) return false;
                if (req.isForMainFrame() && req.hasGesture() && "https".equals(uri.getScheme())) {
                    try { startActivity(new Intent(Intent.ACTION_VIEW, uri)); }
                    catch (android.content.ActivityNotFoundException e) { notice("未找到浏览器"); }
                }
                return true;
            }

            @Override public WebResourceResponse shouldInterceptRequest(WebView view, WebResourceRequest req) {
                Uri uri = req.getUrl();
                if (!HOST.equals(uri.getHost())) {
                    if (!req.isForMainFrame() && "https".equals(uri.getScheme())) return null;
                    return missing();
                }
                String path = uri.getPath();
                if (!"GET".equals(req.getMethod()) || path == null) return missing();
                String file = path.equals("/") ? "index.html" : path.substring(1);
                if (!file.matches("[a-z0-9-]+[.](html|js|css|svg|webmanifest)")) return missing();
                String mime = file.endsWith(".js") ? "text/javascript" :
                    file.endsWith(".css") ? "text/css" : file.endsWith(".html") ? "text/html" :
                    file.endsWith(".svg") ? "image/svg+xml" : "application/manifest+json";
                try {
                    return new WebResourceResponse(mime, "UTF-8", 200, "OK",
                        Collections.singletonMap("Content-Security-Policy",
                            "default-src 'none'; script-src 'self'; style-src 'self' 'unsafe-inline'; " +
                            "img-src https: data: blob:; connect-src 'self' https://raw.githubusercontent.com; " +
                            "manifest-src 'self'; frame-src 'none'; base-uri 'none'; form-action 'none'"),
                        getAssets().open(file));
                } catch (IOException e) { return missing(); }
            }
        });
        web.setWebChromeClient(new WebChromeClient() {
            @Override public boolean onShowFileChooser(WebView view, ValueCallback<Uri[]> callback,
                                                       FileChooserParams params) {
                if (chooser != null) chooser.onReceiveValue(null);
                chooser = callback;
                Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE)
                    .setType("*/*");
                try { startActivityForResult(intent, 1); }
                catch (android.content.ActivityNotFoundException e) { chooser = null; return false; }
                return true;
            }
        });
        web.addJavascriptInterface(new Exporter(), "PlayLogFiles");
        web.loadUrl(HOME);
    }

    private WebResourceResponse missing() {
        return new WebResourceResponse("text/plain", "UTF-8", 404, "Not Found",
            Collections.emptyMap(), new ByteArrayInputStream(new byte[0]));
    }

    private void notice(String text) { Toast.makeText(this, text, Toast.LENGTH_LONG).show(); }

    public final class Exporter {
        @JavascriptInterface public void save(String name, String data) {
            if (data.length() > 32000000) { runOnUiThread(() -> notice("文件过大，无法导出")); return; }
            final byte[] bytes;
            try { bytes = Base64.decode(data, Base64.DEFAULT); }
            catch (IllegalArgumentException e) { return; }
            runOnUiThread(() -> {
                if (export != null || isFinishing()) return;
                export = bytes;
                Intent intent = new Intent(Intent.ACTION_CREATE_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE)
                    .setType(name.endsWith(".json") ? "application/json" : "application/octet-stream").putExtra(Intent.EXTRA_TITLE, name.replace('/', '_'));
                try { startActivityForResult(intent, 2); }
                catch (android.content.ActivityNotFoundException e) { export = null; notice("没有可用的保存位置"); }
            });
        }
    }

    @Override protected void onActivityResult(int request, int result, Intent intent) {
        super.onActivityResult(request, result, intent);
        Uri uri = result == RESULT_OK && intent != null ? intent.getData() : null;
        if (uri != null && !"content".equals(uri.getScheme())) uri = null;
        if(request==3 && uri!=null)controls.choose(uri);
        else if (request == 1 && chooser != null) {
            chooser.onReceiveValue(uri == null ? null : new Uri[]{uri});
            chooser = null;
        } else if (request == 2) {
            byte[] bytes = export;
            export = null;
            if (uri == null) return;
            if (bytes == null) { notice("请重新导出"); return; }
            final Uri target = uri;
            new Thread(() -> {
                try (OutputStream out = getContentResolver().openOutputStream(target, "wt")) {
                    if (out == null) throw new IOException();
                    out.write(bytes);
                } catch (IOException | SecurityException e) {
                    runOnUiThread(() -> notice("保存失败，请重试")); return;
                }
                runOnUiThread(() -> notice("已保存"));
            }).start();
        }
    }

    @Override protected void onResume(){super.onResume();controls.resume(true);}
    @Override protected void onPause(){controls.resume(false);super.onPause();}
    @Override protected void onDestroy(){controls.destroy();web.destroy();super.onDestroy();}

    @Override public void onBackPressed() {
        web.evaluateJavascript("(() => {const d=document.querySelector('dialog[open]');" +
            "if(d){d.close();return true}return false})()", closed -> {
                if (!"true".equals(closed)) moveTaskToBack(true);
            });
    }
}
