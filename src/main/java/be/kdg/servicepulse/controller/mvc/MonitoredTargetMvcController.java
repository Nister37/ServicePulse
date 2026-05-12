package be.kdg.servicepulse.controller.mvc;

import be.kdg.servicepulse.business.enums.TargetType;
import be.kdg.servicepulse.business.domain.MonitoredTarget;

import be.kdg.servicepulse.business.services.CheckService;
import be.kdg.servicepulse.business.services.MonitoredTargetService;
import jakarta.validation.Valid;
import org.springframework.stereotype.Controller;
import org.springframework.ui.Model;
import org.springframework.validation.BindingResult;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.servlet.mvc.support.RedirectAttributes;

@Controller
@RequestMapping("/targets")
public class MonitoredTargetMvcController {
    private final MonitoredTargetService monitoredTargetService;
    private final CheckService checkService;

    public MonitoredTargetMvcController(MonitoredTargetService monitoredTargetService, CheckService checkService) {
        this.monitoredTargetService = monitoredTargetService;
        this.checkService = checkService;
    }

    @GetMapping
    public String list(Model model) {
        model.addAttribute("targets", monitoredTargetService.findAll());
        return "targets/list";
    }

    @GetMapping("/new")
    public String form(Model model) {
        MonitoredTarget target = new MonitoredTarget();
        target.setExpectedStatusCode(200);
        target.setTargetType(TargetType.LINK);
        model.addAttribute("target", target);
        model.addAttribute("targetTypes", TargetType.values());
        return "targets/new";
    }

    @PostMapping
    public String create(@ModelAttribute("target") @Valid MonitoredTarget target, BindingResult bindingResult, Model model) {
        if (bindingResult.hasErrors()) {
            model.addAttribute("targetTypes", TargetType.values());
            return "targets/new";
        }
        monitoredTargetService.create(target);
        return "redirect:/targets";
    }

    @GetMapping("/{id}")
    public String details(@PathVariable Long id, Model model) {
        model.addAttribute("target", monitoredTargetService.findById(id));
        model.addAttribute("results", checkService.findResultsForTarget(id));
        return "targets/details";
    }

    @PostMapping("/{id}/delete")
    public String delete(@PathVariable Long id) {
        monitoredTargetService.delete(id);
        return "redirect:/targets";
    }

    @PostMapping("/{id}/check")
    public String checkOne(@PathVariable Long id, RedirectAttributes redirectAttributes) {
        checkService.checkTarget(id);
        redirectAttributes.addFlashAttribute("message", "Check completed.");
        return "redirect:/targets/" + id;
    }

    @PostMapping("/check-all")
    public String checkAll(RedirectAttributes redirectAttributes) {
        checkService.checkAllTargets();
        redirectAttributes.addFlashAttribute("message", "All checks completed.");
        return "redirect:/targets";
    }
}
