// Day 110 - Raft & Paxos concepts. Java 17 single-decree Paxos simulator.
import java.util.ArrayList;
import java.util.List;
public class day_110_raft_paxos_concepts {
    record Promise(int acceptedBallot, String acceptedValue) {}
    static class Acceptor {
        int promised=-1, acceptedBallot=-1; String acceptedValue=null;
        Promise prepare(int ballot) {
            if(ballot<=promised) return null;
            promised=ballot; return new Promise(acceptedBallot,acceptedValue);
        }
        boolean accept(int ballot,String value) {
            if(ballot<promised) return false;
            promised=ballot; acceptedBallot=ballot; acceptedValue=value; return true;
        }
    }
    static String paxosRound(List<Acceptor> nodes,int ballot,String proposed) {
        List<Promise> promises=new ArrayList<>();
        for(Acceptor n:nodes){Promise p=n.prepare(ballot);if(p!=null)promises.add(p);}
        int quorum=nodes.size()/2+1;
        if(promises.size()<quorum)return "NO_PREPARE_QUORUM";
        Promise highest=promises.stream().filter(p->p.acceptedValue()!=null)
            .max((a,b)->Integer.compare(a.acceptedBallot(),b.acceptedBallot())).orElse(null);
        String value=highest==null?proposed:highest.acceptedValue();
        long accepted=nodes.stream().filter(n->n.accept(ballot,value)).count();
        return accepted>=quorum?"DECIDED "+value:"NO_ACCEPT_QUORUM";
    }
    public static void main(String[] args) {
        List<Acceptor> nodes=List.of(new Acceptor(),new Acceptor(),new Acceptor(),new Acceptor(),new Acceptor());
        System.out.println("Raft reminder: a candidate needs a majority of votes in its term.");
        System.out.println("Paxos round: "+paxosRound(nodes,7,"config-v1"));
        System.out.println("Next ballot: "+paxosRound(nodes,8,"config-v2"));
        System.out.println("Simplified single-decree teaching model only.");
    }
}
