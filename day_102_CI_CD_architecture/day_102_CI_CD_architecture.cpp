#include <algorithm>
#include <chrono>
#include <iomanip>
#include <iostream>
#include <map>
#include <set>
#include <sstream>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <vector>

using namespace std;

enum class JobStatus {
    Pending,
    Running,
    Success,
    Failed,
    Skipped
};

enum class PipelineStage {
    Build,
    Test,
    Security,
    Package,
    Deployment
};

enum class Environment {
    Development,
    Staging,
    Production
};

enum class MergeStrategy {
    MergeCommit,
    Squash,
    Rebase
};

string toString(JobStatus status) {
    switch (status) {
        case JobStatus::Pending: return "PENDING";
        case JobStatus::Running: return "RUNNING";
        case JobStatus::Success: return "SUCCESS";
        case JobStatus::Failed: return "FAILED";
        case JobStatus::Skipped: return "SKIPPED";
    }
    throw runtime_error("Invalid job status.");
}

string toString(PipelineStage stage) {
    switch (stage) {
        case PipelineStage::Build: return "BUILD";
        case PipelineStage::Test: return "TEST";
        case PipelineStage::Security: return "SECURITY";
        case PipelineStage::Package: return "PACKAGE";
        case PipelineStage::Deployment: return "DEPLOYMENT";
    }
    throw runtime_error("Invalid stage.");
}

string toString(Environment environment) {
    switch (environment) {
        case Environment::Development: return "DEVELOPMENT";
        case Environment::Staging: return "STAGING";
        case Environment::Production: return "PRODUCTION";
    }
    throw runtime_error("Invalid environment.");
}

struct Commit {
    string sha;
    string message;
    string author;

    void validate() const {
        if (sha.size() < 7 || sha.size() > 64) {
            throw invalid_argument("Invalid commit SHA.");
        }

        if (message.empty() || author.empty()) {
            throw invalid_argument("Commit metadata is incomplete.");
        }
    }
};

struct Branch {
    string name;
    bool protectedBranch = false;
    bool allowsDirectPush = true;
    bool allowsForcePush = false;
    bool allowsDeletion = true;
    string headCommit;
};

struct StatusCheck {
    string name;
    bool required = true;
    bool completed = false;
    bool passed = false;
    string details;
};

struct Review {
    string reviewer;
    bool eligible = false;
    bool dismissed = false;
    bool stale = false;
    bool changesRequested = false;
    bool approved = false;
};

struct PullRequest {
    int id = 0;
    string title;
    string sourceBranch;
    string targetBranch;
    vector<Commit> commits;
    vector<Review> reviews;
    vector<StatusCheck> checks;

    bool draft = false;
    bool open = true;
    bool mergeConflict = false;
    bool conversationsResolved = true;
    bool baseBranchSynchronized = true;

    MergeStrategy strategy = MergeStrategy::Squash;
};

struct ProtectionPolicy {
    string branchName;
    int requiredApprovals = 2;

    bool requireCodeOwnerApproval = true;
    bool dismissStaleApprovals = true;
    bool requireConversationResolution = true;
    bool requireLinearHistory = true;

    bool requireChecks = true;
    bool blockDirectPush = true;
    bool blockForcePush = true;
    bool blockDeletion = true;

    bool allowAdministratorBypass = false;
    bool allowAuthorizedBypass = false;

    set<string> requiredChecks;
    set<string> codeOwners;
};

struct Artifact {
    string name;
    string version;
    string checksum;
    bool verified = false;
};

struct EligibilityResult {
    bool eligible = false;
    vector<string> blockers;
};

class Repository {
private:
    string name;
    unordered_map<string, Branch> branches;
    unordered_map<int, PullRequest> pullRequests;
    unordered_map<string, ProtectionPolicy> policies;
    unordered_map<Environment, Artifact> deployedArtifacts;

public:
    explicit Repository(string repositoryName)
        : name(move(repositoryName)) {
        if (name.empty()) {
            throw invalid_argument("Repository name cannot be empty.");
        }
    }

    void addBranch(const Branch& branch) {
        if (branch.name.empty() || branch.headCommit.empty()) {
            throw invalid_argument("Invalid branch.");
        }

        if (branches.count(branch.name)) {
            throw invalid_argument("Branch already exists.");
        }

        branches.emplace(branch.name, branch);
    }

    void protectBranch(const ProtectionPolicy& policy) {
        if (!branches.count(policy.branchName)) {
            throw invalid_argument("Protected branch does not exist.");
        }

        if (policy.requiredApprovals < 0 ||
            policy.requiredApprovals > 20) {
            throw invalid_argument("Invalid approval threshold.");
        }

        if (policy.requireCodeOwnerApproval &&
            policy.codeOwners.empty()) {
            throw invalid_argument("Code owners must be defined.");
        }

        policies[policy.branchName] = policy;
        branches.at(policy.branchName).protectedBranch = true;
    }

    void createPullRequest(const PullRequest& pr) {
        if (pr.id <= 0 || pr.title.empty()) {
            throw invalid_argument("Invalid Pull Request.");
        }

        if (pullRequests.count(pr.id)) {
            throw invalid_argument("Duplicate Pull Request ID.");
        }

        if (!branches.count(pr.sourceBranch) ||
            !branches.count(pr.targetBranch)) {
            throw invalid_argument("Unknown source or target branch.");
        }

        if (pr.sourceBranch == pr.targetBranch) {
            throw invalid_argument("Source and target must differ.");
        }

        if (pr.commits.empty()) {
            throw invalid_argument("Pull Request requires commits.");
        }

        for (const auto& commit : pr.commits) {
            commit.validate();
        }

        pullRequests.emplace(pr.id, pr);
    }

    PullRequest& getPullRequest(int id) {
        auto it = pullRequests.find(id);

        if (it == pullRequests.end()) {
            throw invalid_argument("Pull Request not found.");
        }

        return it->second;
    }

    const ProtectionPolicy& getPolicy(const string& branch) const {
        auto it = policies.find(branch);

        if (it == policies.end()) {
            throw invalid_argument("No protection policy exists.");
        }

        return it->second;
    }

    void synchronizeBase(int id, const string& latestCommit) {
        auto& pr = getPullRequest(id);

        if (!pr.open || latestCommit.empty()) {
            throw logic_error("Cannot synchronize closed Pull Request.");
        }

        pr.baseBranchSynchronized = true;
        pr.mergeConflict = false;
        pr.targetBranch = pr.targetBranch;
    }

    void reopenPullRequest(int id) {
        auto& pr = getPullRequest(id);

        if (pr.open) {
            throw logic_error("Pull Request is already open.");
        }

        pr.open = true;
        pr.mergeConflict = false;
        pr.baseBranchSynchronized = false;

        // Reopening requires fresh checks and review evaluation.
        for (auto& check : pr.checks) {
            check.completed = false;
            check.passed = false;
        }
    }

    void closePullRequest(int id) {
        auto& pr = getPullRequest(id);

        if (!pr.open) {
            throw logic_error("Pull Request is already closed.");
        }

        pr.open = false;
    }

    EligibilityResult evaluate(
        const PullRequest& pr,
        const ProtectionPolicy& policy,
        bool administrator,
        bool bypassAuthorized
    ) const {
        EligibilityResult result;

        auto block = [&](const string& reason) {
            result.blockers.push_back(reason);
        };

        if (!pr.open) block("Pull Request is closed.");
        if (pr.draft) block("Draft Pull Request cannot merge.");
        if (pr.mergeConflict) block("Merge conflicts exist.");

        if (!pr.baseBranchSynchronized) {
            block("Target branch is not synchronized.");
        }

        if (policy.requireConversationResolution &&
            !pr.conversationsResolved) {
            block("Unresolved review conversations exist.");
        }

        if (policy.requireChecks) {
            for (const auto& required : policy.requiredChecks) {
                auto found = find_if(
                    pr.checks.begin(),
                    pr.checks.end(),
                    [&](const StatusCheck& check) {
                        return check.name == required &&
                            check.completed &&
                            check.passed;
                    }
                );

                if (found == pr.checks.end()) {
                    block("Required check missing or failing: " + required);
                }
            }
        }

        set<string> validApprovers;
        bool codeOwnerApproved = false;
        bool changesRequested = false;

        for (const auto& review : pr.reviews) {
            if (!review.eligible || review.dismissed) continue;

            if (review.changesRequested) {
                changesRequested = true;
            }

            if (
                review.approved &&
                !(policy.dismissStaleApprovals && review.stale)
            ) {
                validApprovers.insert(review.reviewer);

                if (policy.codeOwners.count(review.reviewer)) {
                    codeOwnerApproved = true;
                }
            }
        }

        if (changesRequested) {
            block("An eligible reviewer requested changes.");
        }

        if (
            static_cast<int>(validApprovers.size()) <
            policy.requiredApprovals
        ) {
            block("Insufficient distinct eligible approvals.");
        }

        if (policy.requireCodeOwnerApproval && !codeOwnerApproved) {
            block("Required code-owner approval is missing.");
        }

        if (policy.requireLinearHistory &&
            pr.strategy == MergeStrategy::MergeCommit) {
            block("Merge commit violates linear-history policy.");
        }

        bool bypassAllowed =
            (administrator && policy.allowAdministratorBypass) ||
            (bypassAuthorized && policy.allowAuthorizedBypass);

        if (bypassAllowed) {
            // This model permits an explicitly authorized governance
            // override. The override must be recorded by its caller.
            result.eligible = pr.open && !pr.draft;
            result.blockers.clear();
        } else {
            result.eligible = result.blockers.empty();
        }

        return result;
    }

    void mergePullRequest(
        int id,
        bool administrator = false,
        bool bypassAuthorized = false
    ) {
        auto& pr = getPullRequest(id);
        const auto& policy = getPolicy(pr.targetBranch);

        EligibilityResult decision = evaluate(
            pr,
            policy,
            administrator,
            bypassAuthorized
        );

        if (!decision.eligible) {
            ostringstream message;
            message << "Merge blocked:";

            for (const auto& reason : decision.blockers) {
                message << "\n - " << reason;
            }

            throw logic_error(message.str());
        }

        // Update the target branch only after all gates pass.
        Branch& target = branches.at(pr.targetBranch);

        string mergedCommit = pr.commits.back().sha;
        target.headCommit = mergedCommit;
        pr.open = false;

        cout << "PR #" << id
             << " merged into " << target.name
             << " using strategy "
             << static_cast<int>(pr.strategy)
             << ".\n";
    }

    void directPush(
        const string& branchName,
        const string& commit,
        bool forcePush
    ) {
        auto it = branches.find(branchName);

        if (it == branches.end()) {
            throw invalid_argument("Branch not found.");
        }

        const Branch& branch = it->second;

        if (branch.protectedBranch) {
            const auto& policy = getPolicy(branchName);

            if (policy.blockDirectPush) {
                throw logic_error("Direct push is blocked.");
            }

            if (forcePush && policy.blockForcePush) {
                throw logic_error("Force push is blocked.");
            }
        }

        if (commit.empty()) {
            throw invalid_argument("Commit identifier required.");
        }

        it->second.headCommit = commit;
    }

    void deleteBranch(const string& branchName) {
        auto it = branches.find(branchName);

        if (it == branches.end()) {
            throw invalid_argument("Branch not found.");
        }

        if (it->second.protectedBranch) {
            const auto& policy = getPolicy(branchName);

            if (policy.blockDeletion) {
                throw logic_error("Protected branch cannot be deleted.");
            }
        }

        branches.erase(it);
    }

    void showBranch(const string& branchName) const {
        const auto& branch = branches.at(branchName);

        cout << "Branch: " << branch.name
             << "\nHEAD: " << branch.headCommit
             << "\nProtected: " << boolalpha
             << branch.protectedBranch << "\n";
    }
};

class CIEngine {
public:
    struct Job {
        string id;
        PipelineStage stage;
        vector<string> dependencies;
        JobStatus status = JobStatus::Pending;
    };

    static vector<string> topologicalOrder(
        const vector<Job>& jobs
    ) {
        unordered_map<string, int> indegree;
        unordered_map<string, vector<string>> graph;

        for (const auto& job : jobs) {
            if (job.id.empty() || indegree.count(job.id)) {
                throw invalid_argument("Invalid or duplicate job.");
            }

            indegree[job.id] = 0;
        }

        for (const auto& job : jobs) {
            unordered_set<string> seen;

            for (const auto& dependency : job.dependencies) {
                if (!indegree.count(dependency)) {
                    throw invalid_argument("Unknown job dependency.");
                }

                if (!seen.insert(dependency).second) {
                    throw invalid_argument("Duplicate dependency.");
                }

                graph[dependency].push_back(job.id);
                indegree[job.id]++;
            }
        }

        vector<string> queue;
        for (const auto& entry : indegree) {
            if (entry.second == 0) {
                queue.push_back(entry.first);
            }
        }

        vector<string> order;

        while (!queue.empty()) {
            string current = queue.back();
            queue.pop_back();

            order.push_back(current);

            for (const auto& next : graph[current]) {
                if (--indegree[next] == 0) {
                    queue.push_back(next);
                }
            }
        }

        if (order.size() != jobs.size()) {
            throw logic_error("Pipeline dependency cycle detected.");
        }

        return order;
    }
};

class ReleaseEngine {
public:
    static void deploy(
        const PullRequest& pr,
        const ProtectionPolicy& policy,
        const EligibilityResult& eligibility,
        const Artifact& artifact,
        Environment environment
    ) {
        if (!eligibility.eligible) {
            throw logic_error("Repository governance denied release.");
        }

        if (!artifact.verified || artifact.checksum.empty()) {
            throw logic_error("Artifact integrity verification failed.");
        }

        if (environment == Environment::Production &&
            pr.draft) {
            throw logic_error("Draft cannot reach production.");
        }

        cout << "\nDEPLOYMENT SUCCESSFUL\n"
             << "Environment: " << toString(environment) << "\n"
             << "Artifact: " << artifact.name << "\n"
             << "Version: " << artifact.version << "\n"
             << "Checksum: " << artifact.checksum << "\n";
    }
};

int main() {
    try {
        Repository repository("enterprise-platform");

        repository.addBranch({
            "main", true, false, false, false, "a100001"
        });

        repository.addBranch({
            "feature/payment-api",
            false, true, true, true, "b200002"
        });

        ProtectionPolicy policy;
        policy.branchName = "main";
        policy.requiredApprovals = 2;
        policy.requireCodeOwnerApproval = true;
        policy.dismissStaleApprovals = true;
        policy.requireConversationResolution = true;
        policy.requireLinearHistory = true;
        policy.requireChecks = true;
        policy.blockDirectPush = true;
        policy.blockForcePush = true;
        policy.blockDeletion = true;
        policy.requiredChecks = {
            "build",
            "unit-tests",
            "integration-tests",
            "security-scan"
        };
        policy.codeOwners = {"security-lead"};

        repository.protectBranch(policy);

        Commit commit{
            "b200002",
            "Implement secure payment API",
            "developer-01"
        };

        PullRequest pr;
        pr.id = 101;
        pr.title = "Secure payment API";
        pr.sourceBranch = "feature/payment-api";
        pr.targetBranch = "main";
        pr.commits = {commit};
        pr.draft = false;
        pr.open = true;
        pr.mergeConflict = false;
        pr.conversationsResolved = true;
        pr.baseBranchSynchronized = true;
        pr.strategy = MergeStrategy::Squash;

        pr.reviews = {
            {"reviewer-01", true, false, false, false, true},
            {"reviewer-02", true, false, false, false, true},
            {"security-lead", true, false, false, false, true},
            {"external-user", false, false, false, false, true}
        };

        pr.checks = {
            {"build", true, true, true, "Compiled"},
            {"unit-tests", true, true, true, "120 passed"},
            {"integration-tests", true, true, true, "All passed"},
            {"security-scan", true, true, true, "No blockers"}
        };

        repository.createPullRequest(pr);

        vector<CIEngine::Job> jobs = {
            {"build", PipelineStage::Build, {}},
            {"unit-tests", PipelineStage::Test, {"build"}},
            {"integration-tests", PipelineStage::Test, {"build"}},
            {"security-scan", PipelineStage::Security, {"build"}},
            {"package", PipelineStage::Package,
                {"unit-tests", "integration-tests", "security-scan"}}
        };

        cout << "CI/CD EXECUTION ORDER\n";

        for (const auto& id : CIEngine::topologicalOrder(jobs)) {
            cout << "  " << id << "\n";
        }

        EligibilityResult eligibility = repository.evaluate(
            repository.getPullRequest(101),
            policy,
            false,
            false
        );

        cout << "\nMERGE ELIGIBILITY: "
             << (eligibility.eligible ? "ELIGIBLE" : "BLOCKED")
             << "\n";

        if (!eligibility.eligible) {
            for (const auto& reason : eligibility.blockers) {
                cout << "BLOCKER: " << reason << "\n";
            }
            return 1;
        }

        Artifact artifact{
            "enterprise-payment-api",
            "3.2.0",
            "sha256:verified-build-digest",
            true
        };

        ReleaseEngine::deploy(
            repository.getPullRequest(101),
            policy,
            eligibility,
            artifact,
            Environment::Production
        );

        repository.mergePullRequest(101);

        repository.showBranch("main");

        cout << "\nNEGATIVE TESTS\n";

        try {
            repository.directPush("main", "c300003", false);
        } catch (const exception& ex) {
            cout << "Direct push rejected: " << ex.what() << "\n";
        }

        try {
            repository.deleteBranch("main");
        } catch (const exception& ex) {
            cout << "Branch deletion rejected: " << ex.what() << "\n";
        }

        try {
            vector<CIEngine::Job> cyclic = {
                {"a", PipelineStage::Build, {"b"}},
                {"b", PipelineStage::Test, {"a"}}
            };

            CIEngine::topologicalOrder(cyclic);
        } catch (const exception& ex) {
            cout << "Cycle rejected: " << ex.what() << "\n";
        }

        cout << "\nALL GOVERNANCE CHECKS COMPLETED\n";
    } catch (const exception& ex) {
        cerr << "FATAL ERROR: " << ex.what() << "\n";
        return 1;
    }

    return 0;
}
