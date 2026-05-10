package be.kdg.servicepulse.controller.api;

import be.kdg.servicepulse.business.domain.MonitoredTarget;
import be.kdg.servicepulse.business.services.MonitoredTargetService;
import jakarta.validation.Valid;
import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.*;

import java.util.List;

@RestController
@RequestMapping("/api/targets")
public class MonitoredTargetApiController {
    private final MonitoredTargetService monitoredTargetService;

    public MonitoredTargetApiController(MonitoredTargetService monitoredTargetService) {
        this.monitoredTargetService = monitoredTargetService;
    }

    @GetMapping
    public List<MonitoredTarget> getAll() {
        return monitoredTargetService.findAll();
    }

    @GetMapping("/{id}")
    public MonitoredTarget getById(@PathVariable Long id) {
        return monitoredTargetService.findById(id);
    }

    @PostMapping
    @ResponseStatus(HttpStatus.CREATED)
    public MonitoredTarget create(@RequestBody @Valid MonitoredTarget monitoredTarget) {
        return monitoredTargetService.create(monitoredTarget);
    }

    @DeleteMapping("/{id}")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void delete(@PathVariable Long id) {
        monitoredTargetService.delete(id);
    }
}
