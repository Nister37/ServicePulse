package be.kdg.servicepulse.controller.api;

import be.kdg.servicepulse.business.domain.CheckResult;
import be.kdg.servicepulse.business.services.CheckService;
import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.*;

import java.util.List;

@RestController
@RequestMapping("/api/targets")
public class CheckApiController {
    private final CheckService checkService;

    public CheckApiController(CheckService checkService) {
        this.checkService = checkService;
    }

    @PostMapping("/{id}/check")
    @ResponseStatus(HttpStatus.CREATED)
    public CheckResult checkOne(@PathVariable Long id) {
        return checkService.checkTarget(id);
    }

    @PostMapping("/check-all")
    @ResponseStatus(HttpStatus.CREATED)
    public List<CheckResult> checkAll() {
        return checkService.checkAllTargets();
    }

    @GetMapping("/{id}/results")
    public List<CheckResult> getResults(@PathVariable Long id) {
        return checkService.findResultsForTarget(id);
    }
}
