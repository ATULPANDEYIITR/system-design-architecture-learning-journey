// Day 117 - URL Shortener: reversible Base62 key encoding. Java 17.
public class day_117_url_shortener {
 static final String ALPHABET="0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ";
 static String encode(long value){
  if(value<0)throw new IllegalArgumentException("identifier must be non-negative");
  if(value==0)return "0";StringBuilder out=new StringBuilder();
  while(value>0){int digit=(int)(value%62);out.append(ALPHABET.charAt(digit));value/=62;}
  return out.reverse().toString();
 }
 static long decode(String key){
  if(key==null||key.isEmpty())throw new IllegalArgumentException("empty key");
  long value=0;
  for(char c:key.toCharArray()){int digit=ALPHABET.indexOf(c);if(digit<0)throw new IllegalArgumentException("invalid Base62 character");
   value=Math.addExact(Math.multiplyExact(value,62),digit);}
  return value;
 }
 public static void main(String[]args){for(long id:new long[]{1,62,125,987654}){
  String key=encode(id);System.out.println(id+" -> "+key+" -> "+decode(key));}
  System.out.println("Use unique DB constraints and validate redirect destinations.");
 }
}