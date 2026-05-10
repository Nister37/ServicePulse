package be.kdg.servicepulse.repository;

import be.kdg.servicepulse.business.domain.CheckResult;
import be.kdg.servicepulse.business.domain.MonitoredTarget;
import org.springframework.data.jpa.repository.JpaRepository;

import java.util.List;

public interface CheckResultRepository extends JpaRepository<CheckResult, Long> {
    List<CheckResult> findByTargetOrderByCheckedAtDesc(MonitoredTarget target);
}
