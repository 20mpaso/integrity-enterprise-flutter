package mw.integrity.business;
import android.app.*;
import android.app.job.*;
import android.content.*;
import android.content.pm.PackageManager;
import android.os.Build;
import org.json.*;
import java.util.*;
/** Android-controlled periodic checks; not real-time push. */
final class NotificationJobs {
 static final int JOB=1701;static final String CHANNEL="integrity_updates";
 static synchronized String config(Context c)throws Exception{return new CloudVault(c).read("notification-config");}
 static synchronized void configure(Activity a,String token,String scope)throws Exception {
  String old=config(a);if(old!=null&&!new JSONObject(old).optString("scope").equals(scope))stop(a);
  new CloudVault(a).write("notification-config",new JSONObject().put("token",token).put("scope",scope).toString());channel(a);
  if(Build.VERSION.SDK_INT>=33&&a.checkSelfPermission("android.permission.POST_NOTIFICATIONS")!=PackageManager.PERMISSION_GRANTED&&!a.getPreferences(0).getBoolean("asked-notifications",false)){
   a.getPreferences(0).edit().putBoolean("asked-notifications",true).apply();a.requestPermissions(new String[]{"android.permission.POST_NOTIFICATIONS"},1701);
  }
  JobScheduler scheduler=a.getSystemService(JobScheduler.class);
  if(scheduler.getPendingJob(JOB)==null)scheduler.schedule(new JobInfo.Builder(JOB,new ComponentName(a,NotificationPollService.class)).setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY).setPeriodic(15*60*1000L).setPersisted(true).build());
 }
 static synchronized void stopIfToken(Context c,String token)throws Exception {String raw=config(c);if(raw!=null&&new JSONObject(raw).optString("token").equals(token))stop(c);}
 static synchronized void stop(Context c)throws Exception {
  c.getSystemService(JobScheduler.class).cancel(JOB);c.getSystemService(NotificationManager.class).cancelAll();CloudVault v=new CloudVault(c);v.delete("notification-config");v.delete("notification-seen");
 }
 static void channel(Context c){NotificationChannel n=new NotificationChannel(CHANNEL,"Stock and cash updates",NotificationManager.IMPORTANCE_DEFAULT);n.setDescription("Delivery and cash submissions awaiting review");c.getSystemService(NotificationManager.class).createNotificationChannel(n);}
 static synchronized void show(Context c,JSONArray items,String expectedToken)throws Exception {
  CloudVault vault=new CloudVault(c);String raw=config(c);if(raw==null||!new JSONObject(raw).optString("token").equals(expectedToken))return;
  NotificationManager manager=c.getSystemService(NotificationManager.class);channel(c);
  if(Build.VERSION.SDK_INT>=33&&c.checkSelfPermission("android.permission.POST_NOTIFICATIONS")!=PackageManager.PERMISSION_GRANTED)return;
  if(!manager.areNotificationsEnabled())return;
  String saved=vault.read("notification-seen");JSONArray old=new JSONArray(saved==null?"[]":saved);Set<String> seen=new HashSet<>(),current=new HashSet<>();
  for(int i=0;i<old.length();i++)seen.add(old.getString(i));
  for(int i=0;i<items.length();i++){
   JSONObject item=items.getJSONObject(i);String id=item.getString("id");current.add(id);if(seen.contains(id))continue;
   Intent intent=new Intent(c,MainActivity.class).setAction("mw.integrity.NOTIFICATIONS").addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP|Intent.FLAG_ACTIVITY_SINGLE_TOP);
   PendingIntent open=PendingIntent.getActivity(c,1701,intent,PendingIntent.FLAG_UPDATE_CURRENT|PendingIntent.FLAG_IMMUTABLE);
   manager.notify(id,1,new Notification.Builder(c,CHANNEL).setSmallIcon(R.drawable.notification_icon).setContentTitle(item.getString("title")).setContentText(item.getString("body")).setContentIntent(open).setAutoCancel(true).setVisibility(Notification.VISIBILITY_PRIVATE).build());
  }
  for(String id:seen)if(!current.contains(id))manager.cancel(id,1);
  vault.write("notification-seen",new JSONArray(current).toString());
 }
}
