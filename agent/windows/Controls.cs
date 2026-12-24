using System;
using System.Globalization;
using System.Linq;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Markup;

public partial class Dashboard {
    // Preserve ScrollBar's Track, PageUp/Down commands and native horizontal fallback.
    void InstallControls(){
        if(SystemParameters.HighContrast)return;
        Resources[typeof(ScrollBar)]=XamlReader.Parse(@"<Style xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' TargetType='ScrollBar'>
          <Style.Triggers><Trigger Property='Orientation' Value='Vertical'>
           <Setter Property='Width' Value='15'/><Setter Property='Template'><Setter.Value><ControlTemplate TargetType='ScrollBar'>
           <Grid Background='Transparent'><Track Name='PART_Track' IsDirectionReversed='True'>
             <Track.DecreaseRepeatButton><RepeatButton Command='ScrollBar.PageUpCommand' Opacity='0' Focusable='False'/></Track.DecreaseRepeatButton>
             <Track.Thumb><Thumb><Thumb.Template><ControlTemplate TargetType='Thumb'>
              <Grid Background='Transparent'><Border Name='rail' Width='5' Background='#847F96AC' Margin='0,2' CornerRadius='4'/></Grid>
              <ControlTemplate.Triggers>
               <Trigger Property='IsMouseOver' Value='True'><Setter TargetName='rail' Property='Width' Value='8'/><Setter TargetName='rail' Property='Background' Value='#B885A6C4'/></Trigger>
               <Trigger Property='IsDragging' Value='True'><Setter TargetName='rail' Property='Width' Value='8'/><Setter TargetName='rail' Property='Background' Value='#36AA99'/></Trigger>
              </ControlTemplate.Triggers></ControlTemplate></Thumb.Template></Thumb></Track.Thumb>
             <Track.IncreaseRepeatButton><RepeatButton Command='ScrollBar.PageDownCommand' Opacity='0' Focusable='False'/></Track.IncreaseRepeatButton>
           </Track></Grid></ControlTemplate></Setter.Value></Setter>
          </Trigger></Style.Triggers></Style>");
    }
    static void Mark(FrameworkElement el,bool current){
        AutomationProperties.SetItemStatus(el,current?"已选中":"未选中");
        if(current)el.ToolTip="✓ 已选中";
    }
    TextBox SearchBox(Panel parent,string value,string tip,double width=248){
        var panel=Pop(parent,new DockPanel());
        var holder=Pop(panel,new Border{BorderThickness=new Thickness(1),CornerRadius=new CornerRadius(19),Padding=new Thickness(12,0,6,0),BorderBrush=B(Line),Background=B(Card),Width=width,Height=38,Margin=new Thickness(0,0,8,6),VerticalAlignment=VerticalAlignment.Top});
        var body=new DockPanel();holder.Child=body;
        var glass=Pop(body,new TextBlock{FontFamily=new FontFamily("Segoe MDL2 Assets"),Text="\uE721",Foreground=B(Dim),FontSize=15,VerticalAlignment=VerticalAlignment.Center,Margin=new Thickness(0,0,8,0)});
        var clear=new Canvas{Width=26,Height=26};DockPanel.SetDock(clear,Dock.Right);body.Children.Add(clear);
        var slot=Pop(body,new Grid());
        var search=Pop(slot,new TextBox{Text=value,MaxLength=160,Padding=new Thickness(0),BorderThickness=new Thickness(0),Background=Brushes.Transparent,Foreground=B(Ink),CaretBrush=B(Mint),FontSize=14,VerticalContentAlignment=VerticalAlignment.Center,ToolTip=tip});
        AutomationProperties.SetName(search,tip);
        var hint=Pop(slot,Compact(tip,13,Muted));hint.IsHitTestVisible=false;hint.VerticalAlignment=VerticalAlignment.Center;
        Action changed=()=>{bool empty=search.Text=="";hint.Visibility=empty?Visibility.Visible:Visibility.Hidden;clear.Visibility=!empty?Visibility.Visible:Visibility.Hidden;};
        var key=Click(clear,0,0,26,26,"清空搜索","Transparent",Line,()=>{search.Clear();search.Focus();},13);
        key.Child=new TextBlock{Text="×",Foreground=B(Dim),TextAlignment=TextAlignment.Center,FontSize=17};
        search.GotKeyboardFocus+=delegate{holder.BorderBrush=B(Mint);};search.LostKeyboardFocus+=delegate{holder.BorderBrush=B(Line);};
        search.TextChanged+=delegate{changed();};changed();glass.MouseDown+=delegate{search.Focus();};return search;
    }
    void Choices(Panel host,string[] items,int current,Action<int> set){
        var menu=new ContextMenu{Placement=PlacementMode.Bottom,Background=B(Card),Foreground=B(Ink),BorderBrush=B(Line),Padding=new Thickness(5)};
        if(!SystemParameters.HighContrast)menu.Template=(ControlTemplate)XamlReader.Parse(@"<ControlTemplate xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' TargetType='ContextMenu'><Border Background='{TemplateBinding Background}' BorderBrush='{TemplateBinding BorderBrush}' BorderThickness='1' CornerRadius='10' Padding='5'><ItemsPresenter/></Border></ControlTemplate>");
        for(int i=0;i<items.Length;i++){
            int index=i;
            var choice=new MenuItem{Header=items[i],IsCheckable=true,IsChecked=current==i,Padding=new Thickness(11,7,18,7),Foreground=B(i==current?Mint:Ink)};
            if(!SystemParameters.HighContrast){
                choice.Template=(ControlTemplate)XamlReader.Parse(@"<ControlTemplate xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' TargetType='MenuItem'>
                <Border Name='key' Background='Transparent' CornerRadius='6' Padding='12,7,22,7'>
                <DockPanel><TextBlock Name='check' Width='24'/><ContentPresenter ContentSource='Header'/></DockPanel></Border>
                <ControlTemplate.Triggers><Trigger Property='IsChecked' Value='True'><Setter TargetName='check' Property='Text' Value='✓'/></Trigger>
                <Trigger Property='IsHighlighted' Value='True'><Setter TargetName='key' Property='Background' Value='#5240A397'/></Trigger></ControlTemplate.Triggers></ControlTemplate>");
            }
            choice.Click+=delegate{menu.IsOpen=false;if(index!=current)set(index);else choice.IsChecked=true;};
            menu.Items.Add(choice);
        }
        Tab(host,items[current]+"  ▾",current>0,()=>{menu.IsOpen=true;});
        var key=(Border)((Canvas)host.Children[host.Children.Count-1]).Children[0];
        menu.PlacementTarget=key;key.ContextMenu=menu;AutomationProperties.SetName(key,items[current]);
    }
    void Pager(Panel parent,int number,bool more,Action<int> change,int pages=-1){
        var bar=Pop(parent,new WrapPanel{HorizontalAlignment=HorizontalAlignment.Right,Margin=new Thickness(0,6,0,4)});
        Action<string,int,bool> pageKey=(name,target,enabled)=>{
            Tab(bar,name,false,()=>{if(enabled)change(target);});
            var box=bar.Children[bar.Children.Count-1];box.IsEnabled=enabled;box.Opacity=enabled?1:.45;
        };
        pageKey("上一页",number-1,number>0);
        Label(bar,pages==0?"暂无记录":"第 "+(number+1)+(pages>0?" / "+pages:"")+" 页",14,Ink).Margin=new Thickness(7,7,15,0);
        pageKey("下一页",number+1,more);
    }
    public static bool LocalDay(string raw,out DateTime? day){
        day=null;var input=raw.Trim();if(input.Length==0)return true;
        DateTime value;
        if(!DateTime.TryParseExact(input,new[]{"yyyy.M.d","yyyy-MM-dd"},CultureInfo.InvariantCulture,DateTimeStyles.None,out value)||value.Date==DateTime.MaxValue.Date)return false;
        day=DateTime.SpecifyKind(value.Date,DateTimeKind.Unspecified);return true;
    }
    sealed class DayField {
        public TextBox Box;
        public TextBlock Error;
        public bool Read(out DateTime? date){
            Error.Text="";if(!LocalDay(Box.Text,out date)){Error.Text="日期无效，请检查年月日和闰年。";Box.Focus();return false;}
            Box.Text=date.HasValue?date.Value.ToString("yyyy.MM.dd",CultureInfo.InvariantCulture):"";return true;
        }
    }
    DayField DateControl(Panel parent,string title,DateTime? value){
        var group=Pop(parent,new StackPanel{Margin=new Thickness(0,0,10,0)});
        Label(group,title,13,Dim).Margin=new Thickness(0,1,0,5);
        var row=Pop(group,new WrapPanel());
        var input=Pop(row,new TextBox{Width=130,Height=36,FontSize=15,Padding=new Thickness(9,2,2,2),VerticalContentAlignment=VerticalAlignment.Center,Background=B(Card),Foreground=B(Ink),CaretBrush=B(Mint),BorderBrush=B(Line),Margin=new Thickness(0,0,8,10),Text=value.HasValue?value.Value.ToString("yyyy.MM.dd",CultureInfo.InvariantCulture):"",ToolTip="2016.1.3 或 2016-01-03"});
        AutomationProperties.SetName(input,title);
        var cal=new System.Windows.Controls.Calendar{SelectionMode=CalendarSelectionMode.SingleDate,DisplayDateEnd=DateTime.MaxValue.Date.AddDays(-1)};
        var pop=new System.Windows.Controls.Primitives.Popup{Child=cal,PlacementTarget=input,Placement=PlacementMode.Bottom,StaysOpen=false};
        bool setup=false;
        cal.SelectedDatesChanged+=delegate{if(!setup&&cal.SelectedDate.HasValue){input.Text=cal.SelectedDate.Value.ToString("yyyy.MM.dd",CultureInfo.InvariantCulture);}};
        cal.PreviewKeyDown+=(o,e)=>{if(e.Key==Key.Escape||e.Key==Key.Enter){pop.IsOpen=false;e.Handled=true;input.Focus();}};
        cal.AddHandler(UIElement.MouseLeftButtonUpEvent,new MouseButtonEventHandler((o,e)=>{
            var hit=e.OriginalSource as DependencyObject;
            while(hit is Visual&&!(hit is CalendarDayButton))hit=VisualTreeHelper.GetParent(hit);
            if(hit is CalendarDayButton&&cal.DisplayMode==CalendarMode.Month&&cal.SelectedDate.HasValue)cal.Dispatcher.BeginInvoke(new Action(()=>{Mouse.Capture(null);pop.IsOpen=false;input.Focus();}));
        }),true);
        Tab(row,"日历",false,()=>{DateTime? day;LocalDay(input.Text,out day);setup=true;cal.SelectedDate=day;cal.DisplayDate=day??DateTime.Today;setup=false;pop.IsOpen=true;cal.Focus();});
        ((Canvas)row.Children[row.Children.Count-1]).Tag=pop;
        Tab(row,"不限",false,()=>{input.Clear();input.Focus();});
        var err=Label(group,"",13,"#E69769");err.Margin=new Thickness(0);input.TextChanged+=delegate{err.Text="";};
        return new DayField{Box=input,Error=err};
    }
    static bool Range(DayField start,DayField end,out DateTime? from,out DateTime? until){
        until=null;DateTime? last;
        if(!start.Read(out from)||!end.Read(out last))return false;
        if(last<from){end.Error.Text="结束日期不能早于开始日期。";return false;}
        until=last.HasValue?last.Value.AddDays(1):(DateTime?)null;return true;
    }
}
