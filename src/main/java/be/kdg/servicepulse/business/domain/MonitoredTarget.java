package be.kdg.servicepulse.business.domain;

import jakarta.persistence.*;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Pattern;

import java.time.LocalDateTime;

import be.kdg.servicepulse.business.enum.TargetType;
import lombok.Getter;
import lombok.Setter;

@Getter
@Setter
@Entity
public class MonitoredTarget {
    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @NotBlank
    private String name;

    @NotBlank
    @Pattern(regexp = "https?://.+", message = "URL must start with http:// or https://")
    private String url;

    @Enumerated(EnumType.STRING)
    private TargetType targetType;

    @Min(100)
    @Max(599)
    private Integer expectedStatusCode;

    private String description;

    private LocalDateTime createdAt;

    @PrePersist
    void onCreate() {
        if (createdAt == null) {
            createdAt = LocalDateTime.now();
        }
    }

}
