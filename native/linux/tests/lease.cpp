#include "../backend_p.h"
#include <QTest>
#include <QThread>
using namespace gxde::platform;
using namespace gxde::platform::detail;
namespace {
class Latch final : public IEmergencyStop {
public:
    bool live=false, latched=false, canArm=true;
    Status arm() override { if (!canArm || latched) return {Code::Denied,{}}; live=true; return {}; }
    bool armed() const noexcept override { return live && !latched; }
    bool tripped() const noexcept override { return latched; }
    void trip() noexcept override { latched=true; }
};
class ChannelProbe final : public NativeChannel {
public:
    int mutations=0, closes=0; bool bound=false;
    Channel route = Channel::Accessibility;
    bool failDispatch = false;
    std::function<void()> beforeRead;
    Status list(QList<ComputerWindow> &out) override { out.append({"fixture:1","Editor","fixture",route}); return {}; }
    Status bind(const ComputerWindow &,LeaseLevel,const Permit &allow) override { if (!allow()) return {Code::Denied,{}}; bound=true; return {}; }
    void close() override { ++closes; bound=false; }
    Status inspect(QList<AccessibleNode> &out,const Permit &) override {
        out.append({"field",{},"text","Field",{},true,true}); if (beforeRead) beforeRead(); return {};
    }
    Status capture(QImage &frame,const Permit &) override {
        if (route == Channel::Accessibility) return {Code::Unsupported,{}};
        frame = QImage(1,1,QImage::Format_RGB32); frame.fill(Qt::white); return {};
    }
    Status act(const Input &,const Permit &allow) override {
        if (!allow() || !bound) return {Code::Denied,{}};
        ++mutations; return failDispatch ? Status{Code::Failed,{}} : Status{};
    }
};
struct Fixture {
    std::shared_ptr<Latch> stop=std::make_shared<Latch>();
    ChannelProbe *ch=nullptr;
    std::function<bool()> confirm=[]{return true;};
    int confirmations=0;
    std::unique_ptr<IComputerUseBackend> backend;
    QString lease;
    Fixture() {
        Channels channels; auto ptr=std::make_unique<ChannelProbe>(); ch=ptr.get(); channels.push_back(std::move(ptr));
        Consent consent{[](const auto &,auto,int){return true;}, [this](const auto &,const auto &){++confirmations;return confirm();}};
        backend=guardedBackend(stop,consent,std::move(channels));
    }
    Status grant(LeaseLevel level=LeaseLevel::Control,int ttl=5000) {return backend->acquire("fixture:1",level,ttl,lease);}
    Status capture(){QImage frame;return backend->capture(lease,frame);}
    Status key(const QString &name){return backend->act(lease,{InputKind::Key,{},name,{}});}
    Status observe(){QList<AccessibleNode> out;return backend->inspect(lease,out);}
    Status click(){return backend->act(lease,{InputKind::ClickElement,"field",{},{}});}
};
}
class TestLease : public QObject {
    Q_OBJECT
private Q_SLOTS:
    void readOnlyDoesNotArmOrMutate(){ Fixture f; QVERIFY(f.grant(LeaseLevel::Observe)); QVERIFY(f.observe()); QVERIFY(!f.stop->armed());
        QCOMPARE(f.click().code,Code::Denied); QCOMPARE(f.ch->mutations,0); QCOMPARE(f.confirmations,0); }
    void boundedConsent(){ Fixture f; QCOMPARE(f.grant(LeaseLevel::Control,0).code,Code::Invalid); QCOMPARE(f.grant(LeaseLevel::Control,300001).code,Code::Invalid);
        f.stop->canArm=false; QCOMPARE(f.grant().code,Code::Denied); QVERIFY(!f.ch->bound); QVERIFY(f.lease.isEmpty()); }
    void consumesObservationEvenOnRefusal(){ Fixture f; QVERIFY(f.grant()); QCOMPARE(f.click().code,Code::Invalid); QVERIFY(f.observe());
        f.confirm=[] {return false;}; QCOMPARE(f.click().code,Code::Denied); f.confirm=[]{return true;}; QCOMPARE(f.click().code,Code::Invalid);
        QVERIFY(f.observe()); QVERIFY(f.click()); QCOMPARE(f.click().code,Code::Invalid); QCOMPARE(f.ch->mutations,1); }
    void nestedReleaseAndReplacement(){ Fixture f; QVERIFY(f.grant()); const auto old=f.lease; QVERIFY(f.observe());
        f.confirm=[&]{ f.backend->release(old); return true; }; QCOMPARE(f.click().code,Code::Denied); QCOMPARE(f.ch->mutations,0); QCOMPARE(f.ch->closes,1);
        QVERIFY(f.grant()); QVERIFY(old!=f.lease); QList<AccessibleNode> out; QCOMPARE(f.backend->inspect(old,out).code,Code::Denied); }
    void deadlineDuringConsent(){ Fixture f; QVERIFY(f.grant(LeaseLevel::Control,40)); QVERIFY(f.observe()); f.confirm=[] { QThread::msleep(55); return true; };
        QCOMPARE(f.click().code,Code::Denied); QCOMPARE(f.ch->mutations,0); QCOMPARE(f.ch->closes,1); }
    void deadlineWithoutNextCall(){ Fixture f; QVERIFY(f.grant(LeaseLevel::Observe,30)); QTRY_COMPARE_WITH_TIMEOUT(f.ch->closes,1,400); QVERIFY(!f.ch->bound); }
    void stopDuringReadDiscardsContents(){ Fixture f; QVERIFY(f.grant()); f.ch->beforeRead=[&]{f.stop->trip();}; QList<AccessibleNode> out;
        QCOMPARE(f.backend->inspect(f.lease,out).code,Code::Stopped); QVERIFY(out.isEmpty()); QCOMPARE(f.ch->closes,1); QCOMPARE(f.grant().code,Code::Stopped); }
    void stopBetweenConfirmationAndDispatch(){ Fixture f; QVERIFY(f.grant()); QVERIFY(f.observe()); f.confirm=[&]{f.stop->trip();return true;};
        QCOMPARE(f.click().code,Code::Stopped); QCOMPARE(f.ch->mutations,0); QCOMPARE(f.ch->closes,1); }
    void chordNeedsOneFrameAndOneConfirmation() {
        Fixture f; f.ch->route=Channel::X11; QVERIFY(f.grant());
        QCOMPARE(f.key("Ctrl+C").code, Code::Invalid);
        QVERIFY(f.capture());
        QCOMPARE(f.key("Ctrl+V;Return").code, Code::Unsupported);
        QCOMPARE(f.confirmations,0);
        f.confirm=[] { return false; };
        QCOMPARE(f.key("Ctrl+V").code, Code::Denied);
        QCOMPARE(f.key("Ctrl+V").code, Code::Invalid);
        QCOMPARE(f.ch->mutations,0);
        f.confirm=[] { return true; };
        QVERIFY(f.capture()); QVERIFY(f.key("Ctrl+C"));
        QVERIFY(f.capture()); QVERIFY(f.key("Ctrl+V"));
        QCOMPARE(f.confirmations,3); QCOMPARE(f.ch->mutations,2);
    }
    void switchConsumesLeaseEvenOnAmbiguousFailure() {
        for (bool failure : {false,true}) {
            Fixture f; f.ch->route=Channel::X11; f.ch->failDispatch=failure;
            QVERIFY(f.grant()); QVERIFY(f.capture());
            QCOMPARE(f.key("Alt+Tab").code, failure ? Code::Failed : Code::Ok);
            QCOMPARE(f.ch->closes,1);
            QCOMPARE(f.capture().code,Code::Denied);
            QCOMPARE(f.key("Ctrl+V").code,Code::Denied);
            QCOMPARE(f.ch->mutations,1); QCOMPARE(f.confirmations,1);
        }
    }
    void revokeDuringChordConfirmation() {
        Fixture f; f.ch->route=Channel::X11; QVERIFY(f.grant()); QVERIFY(f.capture());
        f.confirm=[&]{f.ch->onTargetLost();return true;};
        QCOMPARE(f.key("Ctrl+V").code,Code::Denied); QCOMPARE(f.capture().code,Code::Denied);
        QCOMPARE(f.ch->mutations,0);
    }
    void portalCannotSendChords() {
        Fixture f; f.ch->route=Channel::WaylandPortal;
        QCOMPARE(f.grant().code,Code::Unsupported);
        QVERIFY(f.grant(LeaseLevel::Observe)); QVERIFY(f.capture());
        QCOMPARE(f.key("Alt+Tab").code,Code::Denied); QCOMPARE(f.confirmations,0);
    }
};
QTEST_GUILESS_MAIN(TestLease)
#include "lease.moc"
