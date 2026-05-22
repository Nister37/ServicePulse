package be.kdg.servicepulse.business.services;

import be.kdg.servicepulse.business.domain.MonitoredTarget;
import be.kdg.servicepulse.exceptions.ResourceNotFoundException;
import be.kdg.servicepulse.repository.MonitoredTargetRepository;
import jakarta.validation.Valid;
import org.springframework.cache.annotation.CacheEvict;
import org.springframework.cache.annotation.Cacheable;
import org.springframework.cache.annotation.Caching;
import org.springframework.stereotype.Service;

import java.util.List;

@Service
public class MonitoredTargetService {
    private final MonitoredTargetRepository monitoredTargetRepository;

    public MonitoredTargetService(MonitoredTargetRepository monitoredTargetRepository) {
        this.monitoredTargetRepository = monitoredTargetRepository;
    }

    @Cacheable(value = "targets", key = "'all'")
    public List<MonitoredTarget> findAll() {
        return monitoredTargetRepository.findAll();
    }

    @Cacheable(value = "targets", key = "#id")
    public MonitoredTarget findById(Long id) {
        return monitoredTargetRepository.findById(id)
                .orElseThrow(() -> new ResourceNotFoundException("Target not found: " + id));
    }

    @CacheEvict(value = "targets", allEntries = true)
    public MonitoredTarget create(@Valid MonitoredTarget monitoredTarget) {
        monitoredTarget.setId(null);
        return monitoredTargetRepository.save(monitoredTarget);
    }

    @Caching(evict = {
            @CacheEvict(value = "targets", allEntries = true),
            // also evict cached check results for this target since they are cascade-deleted
            @CacheEvict(value = "checkResults", key = "#id")
    })
    public void delete(Long id) {
        MonitoredTarget target = findById(id);
        monitoredTargetRepository.delete(target);
    }
}
