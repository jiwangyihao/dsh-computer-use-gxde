#include "../emergency_p.h"
#include <QTest>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusMetaType>
#include <QDBusVirtualObject>
#include <QProcess>
#include <QScopeGuard>
#include <QElapsedTimer>
#include <QGuiApplication>
#include <xcb/xcb.h>
#include <X11/Xlib.h>
#include <X11/keysym.h>
#include <X11/extensions/XTest.h>
#undef Status
#undef None
using namespace gxde::platform;
namespace {
constexpr auto svc="org.freedesktop.portal.Desktop", base="/org/freedesktop/portal/desktop", iface="org.freedesktop.portal.GlobalShortcuts";
class Portal final : public QDBusVirtualObject {
public:
    QString session; bool deny=false;
    QString introspect(const QString &) const override {return {};}
    bool handleMessage(const QDBusMessage &m,const QDBusConnection &c) override {
        const auto args=m.arguments();
        if (m.member()=="Close") {c.send(m.createReply()); return true;}
        if (m.interface()=="test.Stop") {
            if(m.member()=="Deny") deny=true;
            if(m.member()=="Trigger") {auto sig=QDBusMessage::createSignal(base,iface,"Activated"); sig << QVariant::fromValue(QDBusObjectPath(session)) << QStringLiteral("gxde-stop") << qulonglong(0) << QVariantMap{};c.send(sig);}
            if(m.member()=="Revoke") {auto sig=QDBusMessage::createSignal(session,"org.freedesktop.portal.Session","Closed"); sig << QVariantMap{};c.send(sig);}
            c.send(m.createReply());return true;
        }
        if(m.interface()!=iface || (m.member()!="CreateSession" && m.member()!="BindShortcuts")) return false;
        const auto opts=qdbus_cast<QVariantMap>(args.last()); const auto user=m.service().mid(1).replace('.','_');
        const auto req=QString(base)+"/request/"+user+'/'+opts.value("handle_token").toString();
        QVariantMap results;
        if(m.member()=="CreateSession") {session=QString(base)+"/session/"+user+'/'+opts.value("session_handle_token").toString();results.insert("session_handle",session);}
        else { // Copy the advertised wire type from the request; report the negotiated physical trigger.
            QDBusArgument bound; bound.beginArray(qDBusRegisterMetaType<QPair<QString,QVariantMap>>());
            bound << qMakePair(QStringLiteral("gxde-stop"),QVariantMap{{"trigger_description","Ctrl+Alt+Esc"}});bound.endArray();results.insert("shortcuts",QVariant::fromValue(bound));
        }
        c.send(m.createReply(QVariant::fromValue(QDBusObjectPath(req))));
        auto response=QDBusMessage::createSignal(req,"org.freedesktop.portal.Request","Response");response << uint(deny?1:0) << results; c.send(response);return true;
    }
};
}
class EmergencyTests : public QObject {
    Q_OBJECT
    static void call(const QString &name) {QDBusConnection::sessionBus().call(QDBusMessage::createMethodCall(svc,base,"test.Stop",name));}
private Q_SLOTS:
    void initTestCase(){QVERIFY2(qgetenv("XDG_CURRENT_DESKTOP")=="GXDE-ISOLATED-TEST","Run only through isolated CTest");}
    void chordAndShake_data(){QTest::addColumn<bool>("shake");QTest::newRow("hotkey")<<false;QTest::newRow("shake")<<true;}
    void chordAndShake(){
        QFETCH(bool,shake);Display *d=XOpenDisplay(nullptr);QVERIFY(d);auto close=qScopeGuard([&]{XCloseDisplay(d);});
        int event,error,major,minor;QVERIFY(XTestQueryExtension(d,&event,&error,&major,&minor));
        auto stop=createEmergencyStop(); auto arm=stop->arm();QVERIFY2(arm,qPrintable(arm.message)); QVERIFY(stop->armed());QThread::msleep(10);
        QElapsedTimer t; t.start();
        if(shake){ for(int i=0;i<8 && !stop->tripped();++i){XTestFakeMotionEvent(d,DefaultScreen(d),i%2?250:100,250,0);XSync(d,False);QThread::msleep(10);} }
        else { int keys[]={XK_Control_L,XK_Alt_L,XK_Escape};for(auto k:keys)XTestFakeKeyEvent(d,XKeysymToKeycode(d,k),True,0);
            for(int i=2;i>=0;--i)XTestFakeKeyEvent(d,XKeysymToKeycode(d,keys[i]),False,0); XSync(d,False); }
        // Deliberately do not pump the Qt GUI event loop while timing the independent monitor.
        while(!stop->tripped() && t.elapsed()<200)QThread::msleep(1);
        qInfo("%s to terminal latch: %lld ms",shake?"pointer gesture":"stop chord",static_cast<long long>(t.elapsed()));
        QVERIFY(stop->tripped());QVERIFY(t.elapsed()<200);QVERIFY(!stop->armed());QCOMPARE(stop->arm().code,Code::Stopped);
    }
    void shortcutConflicts() {
        Display *d = XOpenDisplay(nullptr); QVERIFY(d);
        auto close = qScopeGuard([&]{ XCloseDisplay(d); });
        auto *peer = xcb_connect(nullptr, nullptr); QVERIFY(!xcb_connection_has_error(peer));
        auto disconnect = qScopeGuard([&]{ xcb_disconnect(peer); });
        const auto esc = XKeysymToKeycode(d, XK_Escape);
        const auto root = DefaultRootWindow(d);
        const auto grab = [&](unsigned mask) {
            auto *error = xcb_request_check(peer, xcb_grab_key_checked(peer, false, root, mask, esc,
                                                                      XCB_GRAB_MODE_ASYNC, XCB_GRAB_MODE_ASYNC));
            const int code = error ? error->error_code : 0;
            std::free(error);
            return code;
        };
        constexpr unsigned primary = ControlMask | Mod1Mask, backup = primary | ShiftMask;
        auto stop = createEmergencyStop();
        QVERIFY(stop->arm());
        QCOMPARE(detail::x11StopShortcut(*stop), QStringLiteral("Ctrl+Alt+Escape"));
        QCOMPARE(grab(backup), 0); // No second passive grab when the preferred chord works.
        detail::releaseIdleMonitor(*stop);
        xcb_ungrab_key(peer, esc, root, backup);
        QCOMPARE(grab(primary | LockMask | Mod2Mask), 0);
        QVERIFY(stop->arm());
        QCOMPARE(detail::x11StopShortcut(*stop), QStringLiteral("Ctrl+Alt+Shift+Escape"));
        QCOMPARE(grab(primary), 0); // The previous partial registration was rolled back.
        QCOMPARE(grab(backup), XCB_ACCESS);
        for (auto sym : {XK_Control_L, XK_Alt_L, XK_Shift_L, XK_Escape})
            XTestFakeKeyEvent(d, XKeysymToKeycode(d, sym), True, 0);
        for (auto sym : {XK_Escape, XK_Shift_L, XK_Alt_L, XK_Control_L})
            XTestFakeKeyEvent(d, XKeysymToKeycode(d, sym), False, 0);
        XSync(d, False);
        QTRY_VERIFY_WITH_TIMEOUT(stop->tripped(), 200);
        stop.reset();
        QCOMPARE(grab(backup | Mod2Mask), 0);
        stop = createEmergencyStop();
        QCOMPARE(stop->arm().code, Code::Denied);
        QVERIFY(!stop->armed());
        QCOMPARE(grab(backup), 0); // Failure also releases the fallback's partial grabs.
    }
    void mappingChange_data() {
        QTest::addColumn<bool>("modifiers");
        QTest::newRow("keysyms") << false;
        QTest::newRow("modifiers") << true;
    }
    void mappingChange() {
        QFETCH(bool, modifiers);
        Display *d = XOpenDisplay(nullptr); QVERIFY(d);
        auto close = qScopeGuard([&]{ XCloseDisplay(d); });
        auto stop = createEmergencyStop(); QVERIFY(stop->arm());
        auto *mods = XGetModifierMapping(d); QVERIFY(mods);
        auto freeMods = qScopeGuard([&]{ XFreeModifiermap(mods); });
        QCOMPARE(XSetModifierMapping(d, mods), MappingSuccess);
        XSync(d, False);
        QTest::qWait(40);
        QVERIFY(stop->armed()); // A refresh with identical maps is not a stop.
        const auto esc = XKeysymToKeycode(d, XK_Escape);
        int n = 0;
        auto *keys = XGetKeyboardMapping(d, esc, 1, &n); QVERIFY(keys && n);
        auto restore = qScopeGuard([&]{
            if (modifiers) XSetModifierMapping(d, mods);
            else XChangeKeyboardMapping(d, esc, n, keys, 1);
            XSync(d, False);
            XFree(keys);
        });
        if (modifiers) {
            auto *changed = XGetModifierMapping(d); QVERIFY(changed);
            auto clean = qScopeGuard([&]{ XFreeModifiermap(changed); });
            changed = XDeleteModifiermapEntry(changed, XKeysymToKeycode(d, XK_Control_L), ControlMapIndex);
            QCOMPARE(XSetModifierMapping(d, changed), MappingSuccess);
        } else {
            KeySym replacement = XK_F12;
            XChangeKeyboardMapping(d, esc, 1, &replacement, 1);
        }
        XSync(d, False);
        QTRY_VERIFY_WITH_TIMEOUT(stop->tripped(), 200);
        QCOMPARE(stop->arm().code, Code::Stopped);
    }
    void portalAuthorization_data(){QTest::addColumn<QString>("action");for(auto s:{"Deny","Trigger","Revoke"})QTest::newRow(s)<<QString(s);}
    void portalAuthorization(){QFETCH(QString,action);QProcess child;child.start(QCoreApplication::applicationFilePath(),{"--portal"});QVERIFY(child.waitForReadyRead(3000));
        auto cleanup=qScopeGuard([&]{child.terminate();child.waitForFinished(2000);qputenv("XDG_SESSION_TYPE","x11");});
        qputenv("XDG_SESSION_TYPE","wayland");if(action=="Deny")call(action);auto stop=createEmergencyStop();auto armed=stop->arm();
        if(action=="Deny"){QCOMPARE(armed.code,Code::Denied);QVERIFY(!stop->armed());return;}
        QVERIFY2(armed,qPrintable(armed.message));call(action);QTRY_VERIFY_WITH_TIMEOUT(stop->tripped(),500);QVERIFY(!stop->armed());
    }
};
int main(int argc,char **argv){
    QGuiApplication app(argc,argv);
    if(app.arguments().contains("--portal")){Portal portal;auto c=QDBusConnection::sessionBus();if(!c.registerVirtualObject(base,&portal,QDBusConnection::SubPath)||!c.registerService(svc))return 1;
        std::puts("ready");std::fflush(stdout);return app.exec();}
    EmergencyTests tests;return QTest::qExec(&tests,argc,argv);
}
#include "emergency.moc"
