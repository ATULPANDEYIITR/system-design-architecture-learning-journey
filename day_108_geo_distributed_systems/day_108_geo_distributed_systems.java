// Day 108 - Geo-Distributed Systems. Requires Java 17.
import java.util.List;
import java.util.Optional;

public class day_108_geo_distributed_systems {
    record Region(String name, String residency, boolean healthy, int p95Ms, int lagSeconds) {}

    static Optional<Region> chooseRegion(List<Region> regions, String residency, int maxLagSeconds) {
        // Filter hard constraints before ordering by the performance objective.
        return regions.stream()
            .filter(r -> r.healthy() && r.residency().equals(residency))
            .filter(r -> r.lagSeconds() <= maxLagSeconds)
            .min((a, b) -> Integer.compare(a.p95Ms(), b.p95Ms()));
    }

    public static void main(String[] args) {
        List<Region> regions = List.of(
            new Region("ap-south","IN",true,42,12),
            new Region("ap-southeast","SG",true,68,3),
            new Region("eu-west","EU",true,95,2),
            new Region("us-east","US",false,28,0)
        );
        for (String domain : List.of("IN","EU","US")) {
            Optional<Region> selected = chooseRegion(regions, domain, 30);
            if (selected.isPresent()) {
                Region r = selected.get();
                System.out.println(domain + ": route to " + r.name() + " (" + r.p95Ms() + " ms p95)");
            } else System.out.println(domain + ": no eligible region; fail safely");
        }
        System.out.println("Residency and health are hard routing constraints.");
    }
}
