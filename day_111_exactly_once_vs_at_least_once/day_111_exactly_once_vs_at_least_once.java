// Day 111 - delivery semantics and idempotent consumer. Java 17.
import java.util.HashSet;
import java.util.List;
import java.util.Set;
public class day_111_exactly_once_vs_at_least_once {
    record Event(String id, String type, int amount) {}
    public static void main(String[] args) {
        List<Event> events=List.of(
            new Event("evt-1001","order-paid",500),new Event("evt-1002","order-paid",750),
            new Event("evt-1001","order-paid",500),new Event("evt-1003","refund-issued",250),
            new Event("evt-1002","order-paid",750));
        int naiveTotal=events.stream().mapToInt(Event::amount).sum();
        Set<String> processed=new HashSet<>(); int total=0,applied=0;
        for(Event e:events) {
            if(!processed.add(e.id())) { System.out.println("duplicate ignored: "+e.id()); continue; }
            total+=e.amount(); applied++;
        }
        System.out.println("At-least-once: deliveries="+events.size()+", effect total="+naiveTotal);
        System.out.println("Idempotent consumer: unique effects="+applied+", total="+total);
        System.out.println("Persist dedupe key and business update in one database transaction.");
    }
}
