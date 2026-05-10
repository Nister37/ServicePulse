package be.kdg.servicepulse.business.domain;

import jakarta.persistence.*;
import lombok.Getter;
import lombok.Setter;

import java.time.LocalDateTime;

@Getter
@Setter
@Entity
public class CheckResult {
    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @ManyToOne(optional = false, fetch = FetchType.LAZY)
    private MonitoredTarget target;

    private Integer actualStatusCode;
    private Long responseTimeMs;
    private Boolean success;

    @Column(length = 1000)
    private String errorMessage;

    private LocalDateTime checkedAt;

    @PrePersist
    void onCreate() {
        if (checkedAt == null) {
            checkedAt = LocalDateTime.now();
        }
    }

}
