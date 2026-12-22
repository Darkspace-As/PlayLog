package app.darkspace.playlog.preview;

import android.app.AlertDialog;
import android.content.*;
import android.net.Uri;
import android.os.Handler;
import android.text.InputType;
import android.view.*;
import android.webkit.WebView;
import android.widget.*;
import java.util.concurrent.*;
import java.util.function.Consumer;
import org.json.*;

final class MobileControls {
    private final MainActivity app;
    private final WebView web;
    private final SharedPreferences prefs;
    private final ExecutorService worker=Executors.newSingleThreadExecutor();
    private final Handler handler=new Handler(android.os.Looper.getMainLooper());
    private final Runnable tick=new Runnable(){
        public void run(){
            if(!active)return;
            if(tree()!=null)sync(false);
            handler.postDelayed(this,60000);
        }
    };
    private boolean active,ready,busy;
    private String[] peers={};
    private String status;
    MobileControls(MainActivity app,WebView web){
        this.app=app;this.web=web;
        prefs=app.getSharedPreferences("mobile",Context.MODE_PRIVATE);
        status=prefs.getString("status","等待首次检查");
    }
    private void notice(String s){Toast.makeText(app,s,Toast.LENGTH_LONG).show();}
    private AlertDialog.Builder dialog(String title){return new AlertDialog.Builder(app).setTitle(title);}
    private LinearLayout column(){
        LinearLayout view=new LinearLayout(app);
        view.setOrientation(LinearLayout.VERTICAL);
        int p=(int)(20*app.getResources().getDisplayMetrics().density);
        view.setPadding(p,p/2,p,p/2);
        return view;
    }
    private Button button(String title,Runnable action){
        Button button=new Button(app,null,android.R.attr.borderlessButtonStyle);
        button.setText(title);
        button.setOnClickListener(v->action.run());
        return button;
    }
    View toolbar(){
        LinearLayout bar=new LinearLayout(app);
        bar.setGravity(Gravity.CENTER);
        for(Button b:new Button[]{button("快速记录",this::quick),button("最近游玩",this::recent),button("设备同步",this::folder)}){
            bar.addView(b,new LinearLayout.LayoutParams(0,-2,1));
        }
        return bar;
    }
    void loaded(boolean local){ready=local;if(local)resume(active);}
    void resume(boolean visible){
        active=visible;handler.removeCallbacks(tick);
        if(active&&ready)handler.postDelayed(tick,1200);
    }
    void destroy(){resume(false);worker.shutdown();}
    private void call(String op,JSONObject args,Consumer<JSONObject> result){
        if(!ready||!active||!"https://appassets.androidplatform.net/".equals(web.getUrl())){result.accept(null);return;}
        String command="MobileTransfer.nativeAction("+JSONObject.quote(op)+",JSON.parse("+JSONObject.quote(args.toString())+"))";
        web.evaluateJavascript(command,raw->{
            JSONObject value=null;
            if(active&&ready&&raw!=null)try{value=new JSONObject(raw);}catch(JSONException ignored){}
            result.accept(value);
        });
    }
    private void available(String op,JSONObject args,Consumer<JSONObject> result){
        call(op,args,value->{
            if(!active)return;
            if(value==null)notice("操作未完成。请检查本机档案、未保存的编辑和可用空间。");
            else result.accept(value);
        });
    }
    private EditText field(LinearLayout form,String hint,String initial){
        EditText e=new EditText(app);e.setHint(hint);e.setText(initial);e.setSingleLine();form.addView(e);return e;
    }
    private void chooseGame(Consumer<JSONObject> picked){
        LinearLayout form=column();
        EditText query=field(form,"搜索游戏名、平台、账号或商品 ID","");
        TextView info=new TextView(app);
        form.addView(info);
        ListView list=new ListView(app);
        list.setMinimumHeight((int)(220*app.getResources().getDisplayMetrics().density));
        form.addView(list,new LinearLayout.LayoutParams(-1,(int)(260*app.getResources().getDisplayMetrics().density)));
        LinearLayout pages=new LinearLayout(app);
        Button previous=button("上一页",()->{}),next=button("下一页",()->{});
        pages.addView(previous,new LinearLayout.LayoutParams(0,-2,1));
        pages.addView(next,new LinearLayout.LayoutParams(0,-2,1));
        form.addView(pages);
        final AlertDialog chooser=dialog("从游戏库选择").setView(form).setNegativeButton("取消",null).create();
        final int[] offset={0},generation={0};
        final JSONArray[] results={new JSONArray()};
        Runnable load=()->{
            int request=++generation[0];
            list.setEnabled(false);previous.setEnabled(false);next.setEnabled(false);
            try{
                JSONObject args=new JSONObject().put("query",query.getText().toString()).put("offset",offset[0]);
                call("games",args,value->{
                    if(!chooser.isShowing()||generation[0]!=request)return;
                    if(value==null){info.setText("暂时无法读取游戏库，请重试。");previous.setEnabled(false);next.setEnabled(false);return;}
                    JSONArray rows=value.optJSONArray("items");
                    results[0]=rows==null?new JSONArray():rows;
                    String[] labels=new String[results[0].length()];
                    for(int i=0;i<labels.length;i++){
                        JSONObject r=results[0].optJSONObject(i);
                        labels[i]=r.optString("title")+"\n"+r.optString("platform")+" · "+r.optString("account")+
                            (r.optString("appId").isEmpty()?"":" · "+r.optString("appId"));
                    }
                    list.setAdapter(new ArrayAdapter<>(app,android.R.layout.simple_list_item_1,labels));list.setEnabled(true);
                    int total=value.optInt("total");
                    info.setText(total==0?"暂无匹配游戏，可返回手动输入。":labels.length==0?"结果已变化，请返回上一页":(offset[0]+1)+"–"+(offset[0]+labels.length)+" / "+total);
                    previous.setEnabled(offset[0]>0);next.setEnabled(offset[0]+labels.length<total&&labels.length>0);
                });
            }catch(JSONException ignored){info.setText("请检查搜索文本。");}
        };
        query.setSingleLine(true);
        query.addTextChangedListener(new android.text.TextWatcher(){
            private final Runnable search=()->{offset[0]=0;load.run();};
            public void beforeTextChanged(CharSequence s,int start,int count,int after){}
            public void onTextChanged(CharSequence s,int start,int before,int count){
                generation[0]++;list.setEnabled(false);previous.setEnabled(false);next.setEnabled(false);handler.removeCallbacks(search);handler.postDelayed(search,200);
            }
            public void afterTextChanged(android.text.Editable e){}
        });
        previous.setOnClickListener(v->{offset[0]=Math.max(0,offset[0]-40);load.run();});
        next.setOnClickListener(v->{offset[0]+=40;load.run();});
        list.setOnItemClickListener((parent,v,i,id)->{
            JSONObject r=results[0].optJSONObject(i);
            if(list.isEnabled()&&r!=null){picked.accept(r);chooser.dismiss();}
        });
        chooser.show();
        chooser.getWindow().setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_STATE_ALWAYS_HIDDEN);
        load.run();
    }
    private void quick(){
        available("summary",new JSONObject(),summary->{
            LinearLayout form=column();
            EditText title=field(form,"游戏名称",""),platform=field(form,"平台","Android"),
                alias=field(form,"账号别名（可选）",""),minutes=field(form,"时长（分钟）","30");
            minutes.setInputType(InputType.TYPE_CLASS_NUMBER);
            final JSONObject[] selected={null};
            TextView identity=new TextView(app);
            form.addView(button("从游戏库选择",()->chooseGame(game->{
                selected[0]=game;
                title.setText(game.optString("title"));platform.setText(game.optString("platform"));alias.setText(game.optString("account"));
                identity.setText(game.optString("appId").isEmpty()?"已选游戏":"商品 ID "+game.optString("appId"));
            })));
            form.addView(identity);
            JSONArray accounts=summary.optJSONArray("accounts");
            if(accounts!=null&&accounts.length()>0){
                String[] labels=new String[accounts.length()];
                for(int i=0;i<labels.length;i++){
                    JSONObject a=accounts.optJSONObject(i);labels[i]=a.optString("site")+" · "+a.optString("alias");
                }
                form.addView(button("从本机账号选择",()->dialog("选择账号").setItems(labels,(d,i)->{
                    JSONObject a=accounts.optJSONObject(i);
                    platform.setText(a.optString("site"));alias.setText(a.optString("alias"));
                }).show()));
            }
            ScrollView scroll=new ScrollView(app);scroll.addView(form);
            AlertDialog entry=dialog("记录刚结束的一局").setView(scroll).setPositiveButton("保存",null).setNegativeButton("取消",null).show();
            entry.getButton(-1).setOnClickListener(v->{
                String name=title.getText().toString().trim(),site=platform.getText().toString().trim();
                int duration=0;
                try{duration=Integer.parseInt(minutes.getText().toString());}catch(NumberFormatException ignored){}
                if(name.isEmpty()||name.length()>120||site.isEmpty()||duration<1||duration>1440){
                    notice("填写游戏和平台，时长为 1 至 1440 分钟");return;
                }
                try{
                    JSONObject args=new JSONObject().put("title",name).put("platform",site).put("minutes",duration)
                        .put("account",alias.getText().toString());
                    JSONObject game=selected[0];
                    if(game!=null&&name.equals(game.optString("title"))&&site.equals(game.optString("platform"))&&
                        alias.getText().toString().trim().equals(game.optString("account"))){
                        args.put("gameId",game.optString("id")).put("appId",game.optString("appId")).put("cover",game.optString("cover"));
                    }
                    save(entry,args);
                }catch(JSONException e){notice("无法保存，请检查输入");}
            });
        });
    }
    private void save(AlertDialog entry,JSONObject args){
        entry.getButton(-1).setEnabled(false);
        call("add",args,result->{
            entry.getButton(-1).setEnabled(true);
            if(result==null){notice("未保存，请检查本机档案或可用空间");return;}
            if(result.optBoolean("overlap")){
                dialog("与已有场次重叠").setMessage("统计时重叠时间只计一次。仍要记录吗？").setNegativeButton("取消",null)
                    .setPositiveButton("保存",(d,i)->{
                        try{save(entry,args.put("confirmed",true));}catch(JSONException ignored){}
                    }).show();
            }else if(result.optBoolean("ok")){entry.dismiss();notice("已保存到本机");}
        });
    }
    private void recent(){
        available("summary",new JSONObject(),value->{
            JSONArray rows=value.optJSONArray("recent");
            StringBuilder text=new StringBuilder();
            for(int i=0;rows!=null&&i<rows.length();i++){
                JSONObject r=rows.optJSONObject(i);
                text.append(r.optString("title")).append("\n").append(r.optString("platform"));
                if(!r.optString("account").isEmpty())text.append(" · ").append(r.optString("account"));
                text.append(" · ").append((r.optLong("end")-r.optLong("start"))/60).append(" 分钟\n\n");
            }
            dialog("最近游玩 · 共 "+value.optInt("count")+" 局").setMessage(text.length()==0?"还没有记录，记下刚结束的一局吧。":text.toString().trim())
                .setPositiveButton("快速记录",(d,i)->quick()).setNegativeButton("关闭",null).show();
        });
    }
    private Uri tree(){String value=prefs.getString("tree",null);return value==null?null:Uri.parse(value);}
    private void localAccount(){
        LinearLayout form=column();
        String[] sites={"Steam","Epic","GOG","PSN","Xbox","Switch"};
        Spinner site=new Spinner(app);
        ArrayAdapter<String> adapter=new ArrayAdapter<>(app,android.R.layout.simple_spinner_item,sites);
        adapter.setDropDownViewResource(android.R.layout.simple_spinner_dropdown_item);
        site.setAdapter(adapter);form.addView(site);
        EditText alias=field(form,"账号别名","");
        EditText nickname=field(form,"展示昵称（可选）","");
        TextView hint=new TextView(app);
        hint.setText("仅创建本机档案，不代表已经登录平台。");
        form.addView(hint);
        AlertDialog entry=dialog("添加本机账号").setView(form).setNegativeButton("取消",null)
            .setPositiveButton("保存账号",null).show();
        entry.getButton(-1).setOnClickListener(v->{
            String name=alias.getText().toString().trim(),display=nickname.getText().toString().trim();
            if(name.isEmpty()||name.length()>128||display.length()>200){notice("请填写有效的账号别名");return;}
            try{
                JSONObject args=new JSONObject().put("site",site.getSelectedItem().toString())
                    .put("alias",name).put("nickname",display);
                entry.getButton(-1).setEnabled(false);
                call("createAccount",args,value->{
                    entry.getButton(-1).setEnabled(true);
                    if(value!=null&&value.optBoolean("ok")){entry.dismiss();notice("已创建本机账号");}
                    else notice("未保存。请检查别名是否重复及本机档案状态。");
                });
            }catch(JSONException e){notice("请核对账号信息");}
        });
    }
    private void folder(){
        if(busy){notice("正在检查目录，请稍候");return;}
        boolean enabled=tree()!=null;
        String[] options=enabled?new String[]{"立即同步","接收其他设备","本机账号与手动导入导出","添加本机账号","停止并撤销文件夹授权"}:
            new String[]{"选择私有文件夹","本机账号与手动导入导出","添加本机账号"};
        dialog(enabled?"同步中 · "+status:"设备同步 · 未开启").setItems(options,(d,i)->{
            if(!enabled&&i==0){
                dialog("开启前台同步？").setMessage("打开应用时每分钟检查一次。账号资料、游戏、场次和个人档案将明文写入所选目录，不含网页登录。接收其他设备内容前会请你确认。仅选择你自己的专用目录。")
                    .setPositiveButton("选择文件夹",(x,y)->{
                        try{app.startActivityForResult(new Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
                            .addFlags(FolderStore.FLAGS|Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION|Intent.FLAG_GRANT_PREFIX_URI_PERMISSION),3);}
                        catch(ActivityNotFoundException e){notice("系统文件选择器不可用");}
                    }).setNegativeButton("取消",null).show();
            }else if(enabled&&i==0)sync(true);
            else if(enabled&&i==1)inbox();
            else if((enabled&&i==3)||(!enabled&&i==2))localAccount();
            else if(enabled&&i==4){
                Uri prior=tree();
                prefs.edit().remove("tree").remove("status").apply();peers=new String[0];status="等待首次检查";
                try{app.getContentResolver().releasePersistableUriPermission(prior,FolderStore.FLAGS);}
                catch(SecurityException ignored){}
                notice("已停止。目录中的原文件仍保留。");
            }else available("open",new JSONObject(),ignored->{});
        }).setNegativeButton("关闭",null).show();
    }
    void choose(Uri uri){
        try{
            app.getContentResolver().takePersistableUriPermission(uri,FolderStore.FLAGS);
            prefs.edit().putString("tree",uri.toString()).apply();status="等待首次检查";
            notice("已开启前台同步，请在设备同步中查看结果");
        }catch(SecurityException e){notice("目录未授予长期读写权限，请更换位置");}
    }
    private void finish(String message,boolean show){
        busy=false;status=message;
        prefs.edit().putString("status",status).apply();
        if(show&&active)notice(message);
    }
    private void sync(boolean show){
        Uri uri=tree();
        if(uri==null||busy||!active)return;
        busy=true;
        call("snapshot",new JSONObject(),packet->{
            if(packet==null||worker.isShutdown()){finish("档案未就绪，稍后重试",show);return;}
            worker.execute(()->{
                try{
                    String[] result=new FolderStore(app,uri).sync(packet.toString());
                    app.runOnUiThread(()->{
                        peers=result;
                        String time=android.text.format.DateFormat.getTimeFormat(app).format(new java.util.Date());
                        finish(time+" 已检查 · 其他设备 "+peers.length+" 台",show);
                    });
                }catch(Exception e){
                    app.runOnUiThread(()->finish("写入未确认，请检查权限、文件版本和目录重命名支持",show));
                }
            });
        });
    }
    private void inbox(){
        if(peers.length==0){notice("未发现其他设备。请先立即同步或从文件导入。");return;}
        String[] choices=peers.clone();
        dialog("选择来源设备").setItems(choices,(d,i)->{
            Uri uri=tree();
            if(busy||uri==null)return;
            busy=true;
            worker.execute(()->{
                try{
                    String text=new FolderStore(app,uri).receive(choices[i]);
                    JSONObject args=new JSONObject().put("text",text);
                    app.runOnUiThread(()->{
                        busy=false;
                        if(!active||!uri.equals(tree()))return;
                        available("preview",args,value->{
                            String summary=value.optString("summary");
                            String ticket=value.optString("ticket");
                            if(ticket.isEmpty())return;
                            String source=value.optString("device").substring(0,8);
                            dialog("核对设备 "+source).setMessage(summary+"\n仅新增，已有项目保留本机版本。")
                                .setOnCancelListener(x->call("cancel",new JSONObject(),ignored->{}))
                                .setNegativeButton("取消",(x,y)->call("cancel",new JSONObject(),ignored->{}))
                                .setPositiveButton("合并",(x,y)->{
                                    if(!uri.equals(tree())){notice("文件夹已更改，请重新预览");return;}
                                    try{call("receive",new JSONObject().put("ticket",ticket),ok->{
                                        if(active)notice(ok==null?"未合并，请重新预览并检查可用空间":"已合并到本机");
                                    });}
                                    catch(JSONException ignored){}
                                }).show();
                        });
                    });
                }catch(Exception e){app.runOnUiThread(()->finish("读取失败，请检查设备文件",true));}
            });
        }).show();
    }
}
