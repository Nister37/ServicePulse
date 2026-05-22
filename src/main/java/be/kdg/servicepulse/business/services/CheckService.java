package be.kdg.servicepulse.business.services;

import be.kdg.servicepulse.business.domain.CheckResult;
import be.kdg.servicepulse.business.domain.MonitoredTarget;
import be.kdg.servicepulse.repository.CheckResultRepository;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.cache.annotation.CacheEvict;
import org.springframework.cache.annotation.Cacheable;
import org.springframework.http.ResponseEntity;
import org.springframework.stereotype.Service;
import org.springframework.http.client.SimpleClientHttpRequestFactory;
import org.springframework.web.client.ResourceAccessException;
import org.springframework.web.client.RestClient;
import org.springframework.web.client.RestClientException;
import org.springframework.http.client.ClientHttpResponse;

import java.io.IOException;
import java.time.Duration;
import java.util.List;

@Service
public class CheckService {
    private final CheckResultRepository checkResultRepository;
    private final MonitoredTargetService monitoredTargetService;
    private final RestClient restClient;

    @Autowired
    public CheckService(CheckResultRepository checkResultRepository, MonitoredTargetService monitoredTargetService) {
        this.checkResultRepository = checkResultRepository;
        this.monitoredTargetService = monitoredTargetService;
        SimpleClientHttpRequestFactory requestFactory = new SimpleClientHttpRequestFactory();
        requestFactory.setConnectTimeout((int) Duration.ofSeconds(5).toMillis());
        requestFactory.setReadTimeout((int) Duration.ofSeconds(5).toMillis());
        this.restClient = RestClient.builder()
                .requestFactory(requestFactory)
                .build();
    }

    // Package-private constructor used in unit tests to inject a mock RestClient
    CheckService(CheckResultRepository checkResultRepository, MonitoredTargetService monitoredTargetService, RestClient restClient) {
        this.checkResultRepository = checkResultRepository;
        this.monitoredTargetService = monitoredTargetService;
        this.restClient = restClient;
    }

    @CacheEvict(value = "checkResults", key = "#targetId")
    public CheckResult checkTarget(Long targetId) {
        MonitoredTarget target = monitoredTargetService.findById(targetId);
        CheckResult result = new CheckResult();
        result.setTarget(target);

        long start = System.currentTimeMillis();
        try {
            ResponseEntity<Void> response = restClient.get()
                    .uri(target.getUrl())
                    .exchange((request, clientResponse) -> toResponseEntity(clientResponse));

            int actualStatus = response.getStatusCode().value();
            long elapsed = System.currentTimeMillis() - start;

            result.setActualStatusCode(actualStatus);
            result.setResponseTimeMs(elapsed);
            result.setSuccess(actualStatus == target.getExpectedStatusCode());
        } catch (ResourceAccessException ex) {
            long elapsed = System.currentTimeMillis() - start;
            result.setResponseTimeMs(elapsed);
            result.setSuccess(false);
            result.setErrorMessage(ex.getMostSpecificCause() != null
                    ? ex.getMostSpecificCause().getMessage()
                    : ex.getMessage());
        } catch (RestClientException ex) {
            long elapsed = System.currentTimeMillis() - start;
            result.setResponseTimeMs(elapsed);
            result.setSuccess(false);
            result.setErrorMessage(ex.getMessage());
        }

        return checkResultRepository.save(result);
    }

    private ResponseEntity<Void> toResponseEntity(ClientHttpResponse clientResponse) throws IOException {
        return ResponseEntity.status(clientResponse.getStatusCode()).build();
    }

    // checkTarget() is called internally here so its @CacheEvict does not fire via the proxy.
    // Evicting all entries after the bulk check ensures consistency.
    @CacheEvict(value = "checkResults", allEntries = true)
    public List<CheckResult> checkAllTargets() {
        return monitoredTargetService.findAll().stream()
                .map(target -> checkTarget(target.getId()))
                .toList();
    }

    @Cacheable(value = "checkResults", key = "#targetId")
    public List<CheckResult> findResultsForTarget(Long targetId) {
        MonitoredTarget target = monitoredTargetService.findById(targetId);
        return checkResultRepository.findByTargetOrderByCheckedAtDesc(target);
    }
}
