// Day 109 - Consensus. Java 17 majority quorum simulator.
import java.util.List;
public class day_109_consensus {
    record Node(String id, boolean available, boolean acknowledged) {}
    static int quorumSize(int clusterSize) {
        if (clusterSize <= 0) throw new IllegalArgumentException("cluster must be positive");
        return clusterSize / 2 + 1;
    }
    static void decide(List<Node> nodes, String proposal) {
        if (proposal == null || proposal.isBlank()) throw new IllegalArgumentException("empty proposal");
        long votes = nodes.stream().filter(n -> n.available() && n.acknowledged()).count();
        int required = quorumSize(nodes.size());
        System.out.println(proposal + ": votes=" + votes + ", quorum=" + required +
            ", decision=" + (votes >= required ? "COMMIT" : "NO_QUORUM"));
    }
    public static void main(String[] args) {
        List<Node> nodes = List.of(
            new Node("n1",true,true), new Node("n2",true,true), new Node("n3",true,true),
            new Node("n4",false,false), new Node("n5",false,false));
        System.out.println("Five-node cluster quorum: " + quorumSize(5));
        decide(nodes, "order-42");
        System.out.println("This simplified model demonstrates quorum; it is not Raft or Paxos.");
    }
}
