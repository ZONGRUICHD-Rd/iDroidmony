// Which of the apps in HarmonyOS' own list (install_list.json) are installed, and what the user has chosen of them (ios/App/Apps.swift). Tested by ios/test/first.cc and `host --adjust apps`.
#pragma once
#include <map>
#include <set>
#include <string>
#include <ctype.h>
#include <stdio.h>
/** An app of the list by the name of its folder. */
enum Kind{ APP_ALWAYS /* HarmonyOS or its setup guide needs it: nothing to choose */, APP_USUAL /* there unless the user does not want it */, APP_MORE /* only if the user wants it: it takes the emulated processor long, and only a real Huawei phone can use it, or it can be had again */ };
static Kind app_kind(const std::string&n,bool removable,bool computer=false){ static const std::set<std::string> usual={"AppCalendar","Calculator","Clock","HmFiles","Camera","HwVideoPlayer"},
    keep={"HwThemeManager","HwSystemManagerForm","HwAntiMisoperation","AiSuggestion","Analytics","HwMapKitHsp","pasteboard_dialog",
      // the setup guide asks for these once a HUAWEI ID is signed in: without them its page "Protect my device" came back for ever (issue 1)
      "LocationEnhanceService","AiDataService","WeatherService","HmFindService","TrustedRing","PasswordVault"},
    more={"AILifeSvc","AiDispatchService","AdsServiceHsp","Ads","AirTouchService","Animatronix","AppAssistant","ArkWebCoreLegacy","AudioAccessoryManager","AutoRegService","BRID","CallAIService","CarDistributedAssistant","CarRescueAssist","CarSatelliteAssistant","CellBroadcast","EmergencyCommunication","FeatureAdvisor","GameService","HealthCore","HiCar","HiviewCare","HuaweiCast","HwAIEngine","HwDac","HwGlassesService","HwHmosVAssistant","HwMMITest","HwMapKit","HwMotionGesture","HwQuickPay","HwServiceAccess","HwStylusFeature","IntelligentScene","InvoiceService","MeeTimeService","MSPES","HwBetaClub","MyFamily","NumberIdentity","PCAccessoryManager","ParentControl","PaymentPromotionHsp","PenglaiModeAssistant","QuickGameEngine","SkyTone","SmartMmsService","SpamShield","Spooler","eSIM","newcallingdcsdk","HiPreviewExt","HSDRFwk",
      // their hardware or service is not there in the machine (SIM, certificate of the shop), or they are large and nothing waits for them
      "AppGallery","AtomicServiceDistributeEngine","CallRecorder","CallSetting","CallUI","CloudShare","CollaborationAnimationEffect","Contacts","DeviceCollaborationHap","DeviceInterconnectivity","ECAEngine","FindNetworkUI","FusionSearchService","HelpFeedback","HiSearch","HiViewX","HmCloudDrive","HuaweiShare","HwProjectMenu","IAPService","Intelligent","MigrateClient","Mms","MusicService","OneHopSvcHost","OUC","PaymentService","Restores","ScreenRecorder","SimCardManagement","SuperDevice","SuperLauncher","WalletService"};
  if(computer&&(n=="SuperLauncher"||(removable&&!more.count(n)&&!keep.count(n))))return APP_USUAL; // of a computer's own apps nothing is known here yet: they are there unless the user does not want them
  return usual.count(n)?APP_USUAL:more.count(n)?APP_MORE:removable&&!keep.count(n)?APP_MORE:APP_ALWAYS; }
/** The user's choice as the app sends it: "all" or "few" for what it does not name, then a line "+NAME" or "-NAME" for each app. */
struct Chosen{ bool on=false,all=false; std::map<std::string,bool> named;
  void read(const std::string&s){ on=all=false; named.clear(); for(size_t i=0;i<s.size();){ size_t e=s.find('\n',i); if(e==s.npos)e=s.size(); std::string l=s.substr(i,e-i); i=e+1; if(l=="all"||l=="few"){ on=true; all=l=="all"; } else if(l.size()>1&&l.size()<100&&(l[0]=='+'||l[0]=='-')){ bool good=true; for(size_t k=1;k<l.size();k++)good&=isalnum((unsigned char)l[k])||l[k]=='_'||l[k]=='.'||l[k]=='-'; if(good)named[l.substr(1)]=l[0]=='+'; } } if(!on)named.clear(); }
  /** `fresh`: Droidmony's newer drivers; without them there is neither a camera nor a video chip, so as long as the user has not chosen, their apps are left out. */
  bool has(const std::string&n,Kind k,bool fresh)const{ if(k==APP_ALWAYS)return true; if(!on)return k==APP_USUAL&&(fresh||(n!="Camera"&&n!="HwVideoPlayer")); auto i=named.find(n); return i!=named.end()?i->second:all||k==APP_USUAL; } };
