package app.darkspace.playlog.preview;

import static app.darkspace.playlog.preview.FolderRecovery.Action.*;

public final class FolderRecoveryTest {
    static void expect(FolderRecovery.Action expected,String prior,String next,String current,String backup){
        if(FolderRecovery.decide(prior,next,current,backup)!=expected)
            throw new AssertionError(expected+" "+prior+" "+next+" "+current+" "+backup);
    }
    public static void main(String[] args){
        expect(RESTART,null,"new",null,null);
        expect(ACCEPT,null,"new","new",null);
        expect(RESTART,"old","new","old",null);
        expect(RESTART,"old","new","old","old");
        expect(RESTORE,"old","new",null,"old");
        expect(ACCEPT,"old","new","new","old");
        expect(ACCEPT,"old","new","new",null);
        expect(STOP,"old","new",null,null);
        expect(STOP,"old","new","foreign","old");
        expect(STOP,"old","new",null,"foreign");
        expect(STOP,"old","new","new","foreign");
        expect(STOP,null,"new",null,"foreign");
        expect(STOP,"old","old","old",null);
        expect(STOP,"old",null,"old",null);
        System.out.println("FolderRecovery: 14 verified transition cases passed");
    }
}
