package be.kdg.servicepulse.business.services;

import be.kdg.servicepulse.business.domain.CheckResult;
import be.kdg.servicepulse.business.domain.MonitoredTarget;
import be.kdg.servicepulse.business.enums.TargetType;
import be.kdg.servicepulse.repository.CheckResultRepository;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.http.ResponseEntity;
import org.springframework.web.client.ResourceAccessException;
import org.springframework.web.client.RestClient;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.*;

class CheckServiceTest {

    private CheckResultRepository checkResultRepository;
    private MonitoredTargetService monitoredTargetService;
    private RestClient restClient;
    @SuppressWarnings("rawtypes")
    private RestClient.RequestHeadersUriSpec uriSpec;
    @SuppressWarnings("rawtypes")
    private RestClient.RequestHeadersSpec headersSpec;

    private CheckService checkService;

    @BeforeEach
    @SuppressWarnings({"unchecked", "rawtypes"})
    void setUp() {
        checkResultRepository = mock(CheckResultRepository.class);
        monitoredTargetService = mock(MonitoredTargetService.class);
        restClient = mock(RestClient.class);
        uriSpec = mock(RestClient.RequestHeadersUriSpec.class);
        headersSpec = mock(RestClient.RequestHeadersSpec.class);

        when(restClient.get()).thenReturn(uriSpec);
        when(uriSpec.uri(anyString())).thenReturn(headersSpec);

        // save() returns whatever is passed in so assertions can inspect the result
        when(checkResultRepository.save(any(CheckResult.class))).thenAnswer(inv -> inv.getArgument(0));

        checkService = new CheckService(checkResultRepository, monitoredTargetService, restClient);
    }

    @Test
    void checkTarget_shouldSucceed_whenActualStatusMatchesExpected() {
        MonitoredTarget target = targetWithExpectedStatus(200);
        when(monitoredTargetService.findById(1L)).thenReturn(target);
        when(headersSpec.exchange(any())).thenReturn(ResponseEntity.ok().build());

        CheckResult result = checkService.checkTarget(1L);

        assertThat(result.getSuccess()).isTrue();
        assertThat(result.getActualStatusCode()).isEqualTo(200);
        assertThat(result.getErrorMessage()).isNull();
    }

    @Test
    void checkTarget_shouldFail_whenActualStatusDiffersFromExpected() {
        MonitoredTarget target = targetWithExpectedStatus(200);
        when(monitoredTargetService.findById(1L)).thenReturn(target);
        when(headersSpec.exchange(any())).thenReturn(ResponseEntity.status(404).build());

        CheckResult result = checkService.checkTarget(1L);

        assertThat(result.getSuccess()).isFalse();
        assertThat(result.getActualStatusCode()).isEqualTo(404);
    }

    @Test
    void checkTarget_shouldFail_whenUrlIsUnreachable() {
        MonitoredTarget target = targetWithExpectedStatus(200);
        when(monitoredTargetService.findById(1L)).thenReturn(target);
        when(headersSpec.exchange(any())).thenThrow(new ResourceAccessException("Connection refused"));

        CheckResult result = checkService.checkTarget(1L);

        assertThat(result.getSuccess()).isFalse();
        assertThat(result.getActualStatusCode()).isNull();
        assertThat(result.getErrorMessage()).isNotBlank();
    }

    private MonitoredTarget targetWithExpectedStatus(int expectedStatusCode) {
        MonitoredTarget target = new MonitoredTarget();
        target.setId(1L);
        target.setName("KDG");
        target.setUrl("https://www.kdg.be");
        target.setTargetType(TargetType.LINK);
        target.setExpectedStatusCode(expectedStatusCode);
        return target;
    }
}


