package be.kdg.servicepulse.repository;

import be.kdg.servicepulse.business.enums.TargetType;
import be.kdg.servicepulse.business.domain.CheckResult;
import be.kdg.servicepulse.business.domain.MonitoredTarget;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.orm.jpa.DataJpaTest;

import java.time.LocalDateTime;
import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;

@DataJpaTest
class CheckResultRepositoryTest {
    @Autowired
    private MonitoredTargetRepository monitoredTargetRepository;

    @Autowired
    private CheckResultRepository checkResultRepository;

    @Test
    void shouldReturnResultsForTargetOrderedByCheckedAtDesc() {
        MonitoredTarget target = new MonitoredTarget();
        target.setName("KDG");
        target.setUrl("https://www.kdg.be");
        target.setTargetType(TargetType.LINK);
        target.setExpectedStatusCode(200);
        MonitoredTarget savedTarget = monitoredTargetRepository.save(target);

        CheckResult older = new CheckResult();
        older.setTarget(savedTarget);
        older.setActualStatusCode(200);
        older.setResponseTimeMs(120L);
        older.setSuccess(true);
        older.setCheckedAt(LocalDateTime.now().minusMinutes(5));
        checkResultRepository.save(older);

        CheckResult newer = new CheckResult();
        newer.setTarget(savedTarget);
        newer.setActualStatusCode(404);
        newer.setResponseTimeMs(160L);
        newer.setSuccess(false);
        newer.setCheckedAt(LocalDateTime.now().minusMinutes(1));
        checkResultRepository.save(newer);

        List<CheckResult> results = checkResultRepository.findByTargetOrderByCheckedAtDesc(savedTarget);

        assertThat(results).hasSize(2);
        assertThat(results.get(0).getActualStatusCode()).isEqualTo(404);
        assertThat(results.get(1).getActualStatusCode()).isEqualTo(200);
    }
}
