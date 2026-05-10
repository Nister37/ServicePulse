package be.kdg.servicepulse.controller.mvc;

import be.kdg.servicepulse.business.domain.CheckResult;
import be.kdg.servicepulse.business.domain.MonitoredTarget;
import be.kdg.servicepulse.business.services.CheckService;
import be.kdg.servicepulse.business.services.MonitoredTargetService;
import org.springframework.stereotype.Controller;
import org.springframework.ui.Model;
import org.springframework.web.bind.annotation.GetMapping;

import java.util.ArrayList;
import java.util.List;

@Controller
public class DashboardController {
    private final MonitoredTargetService monitoredTargetService;
    private final CheckService checkService;

    public DashboardController(MonitoredTargetService monitoredTargetService, CheckService checkService) {
        this.monitoredTargetService = monitoredTargetService;
        this.checkService = checkService;
    }

    @GetMapping("/")
    public String dashboard(Model model) {
        List<MonitoredTarget> targets = monitoredTargetService.findAll();
        int success = 0;
        int failed = 0;
        List<CheckResult> recentResults = new ArrayList<>();

        for (MonitoredTarget target : targets) {
            List<CheckResult> results = checkService.findResultsForTarget(target.getId());
            if (!results.isEmpty()) {
                CheckResult latest = results.getFirst();
                recentResults.add(latest);
                if (Boolean.TRUE.equals(latest.getSuccess())) {
                    success++;
                } else {
                    failed++;
                }
            }
        }

        model.addAttribute("totalTargets", targets.size());
        model.addAttribute("successfulLatestChecks", success);
        model.addAttribute("failedLatestChecks", failed);
        model.addAttribute("recentResults", recentResults);
        return "dashboard";
    }
}
