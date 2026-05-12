package be.kdg.servicepulse.business.domain;

import jakarta.persistence.*;
import lombok.Getter;
import lombok.Setter;

import java.time.LocalDateTime;

@Getter
@Setter
@Entity
@Table(indexes = {
        @Index(name = "idx_check_result_target_checked_at", columnList = "target_id,checked_at"),
        @Index(name = "idx_check_result_checked_at", columnList = "checked_at")
})
public class CheckResult {
    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @ManyToOne(optional = false, fetch = FetchType.EAGER)
    @JoinColumn(name = "target_id", nullable = false)
    private MonitoredTarget target;

    @Column
    private Integer actualStatusCode;
    @Column
    private Long responseTimeMs;
    @Column(nullable = false)
    private Boolean success;

    @Column(length = 1000)
    private String errorMessage;

    @Column(nullable = false, updatable = false)
    private LocalDateTime checkedAt;

    @PrePersist
    void onCreate() {
        if (checkedAt == null) {
            checkedAt = LocalDateTime.now();
        }
    }

}
