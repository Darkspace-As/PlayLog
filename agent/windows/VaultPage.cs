public partial class Dashboard{
    string VaultStatus(){return "尚未扫描";}
    void VaultPage(){var p=new System.Windows.Controls.StackPanel();PageHeader(p,VaultStatus(),Act("整库存档检查",AuditList));StackView(p);}
}