// Day 120 - Global-Scale Platform: capacity estimates and tenant sharding.
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
public class day_120_global_scale_platform{
 static double averageQps(double dau,double requestsPerDay){return dau*requestsPerDay/86400.0;}
 static double peakQps(double dau,double requestsPerDay,double peakFactor){return averageQps(dau,requestsPerDay)*peakFactor;}
 static double storageGb(double dau,double requestsPerDay,double eventKb,double days,double replicas){
  return dau*requestsPerDay*eventKb*1024*days*replicas/Math.pow(1024,3);
 }
 static int shard(String tenant,int count)throws Exception{
  if(count<=0)throw new IllegalArgumentException("shard count must be positive");
  byte[] hash=MessageDigest.getInstance("SHA-256").digest(tenant.getBytes(StandardCharsets.UTF_8));
  long prefix=ByteBuffer.wrap(hash,0,8).getLong()&Long.MAX_VALUE;return (int)(prefix%count);
 }
 public static void main(String[]args)throws Exception{
  System.out.printf("Average QPS: %.2f%n",averageQps(10_000_000,30));
  System.out.printf("Peak QPS: %.2f%n",peakQps(10_000_000,30,4));
  System.out.printf("Replicated storage GB: %.2f%n",storageGb(10_000_000,30,1.5,30,3));
  for(String tenant:new String[]{"tenant-A","tenant-B","tenant-C"})System.out.println(tenant+" shard="+shard(tenant,64));
  System.out.println("Production needs resharding, hot-key controls, region failover and SLOs.");
 }
}