package be.kdg.servicepulse.repository;

import be.kdg.servicepulse.business.domain.MonitoredTarget;

import org.springframework.data.jpa.repository.JpaRepository;

public interface MonitoredTargetRepository extends JpaRepository<MonitoredTarget, Long> {
}
