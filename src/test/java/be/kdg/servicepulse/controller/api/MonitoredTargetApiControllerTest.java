package be.kdg.servicepulse.controller.api;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.request.MockMvcRequestBuilders;
import org.springframework.test.web.servlet.result.MockMvcResultMatchers;
import org.springframework.transaction.annotation.Transactional;

@SpringBootTest
@AutoConfigureMockMvc
@Transactional
class MonitoredTargetApiControllerTest {

    @Autowired
    private MockMvc mockMvc;

    @Test
    void getHealth_shouldReturn200WithStatusUp() throws Exception {
        mockMvc.perform(MockMvcRequestBuilders.get("/api/health"))
                .andExpect(MockMvcResultMatchers.status().isOk())
                .andExpect(MockMvcResultMatchers.jsonPath("$.status").value("UP"));
    }

    @Test
    void createTarget_withValidBody_shouldReturn201AndCreatedTarget() throws Exception {
        String validBody = """
                {"name":"KDG Site","url":"https://www.kdg.be","targetType":"LINK","expectedStatusCode":200}
                """;

        mockMvc.perform(MockMvcRequestBuilders.post("/api/targets")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(validBody))
                .andExpect(MockMvcResultMatchers.status().isCreated())
                .andExpect(MockMvcResultMatchers.jsonPath("$.name").value("KDG Site"))
                .andExpect(MockMvcResultMatchers.jsonPath("$.url").value("https://www.kdg.be"));
    }

    @Test
    void createTarget_withBlankName_shouldReturn400WithErrorField() throws Exception {
        String invalidBody = """
                {"name":"","url":"https://www.kdg.be","targetType":"LINK","expectedStatusCode":200}
                """;

        mockMvc.perform(MockMvcRequestBuilders.post("/api/targets")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(invalidBody))
                .andExpect(MockMvcResultMatchers.status().isBadRequest())
                .andExpect(MockMvcResultMatchers.jsonPath("$.error").exists());
    }

    @Test
    void getTargetById_withNonExistentId_shouldReturn404WithErrorField() throws Exception {
        mockMvc.perform(MockMvcRequestBuilders.get("/api/targets/99999"))
                .andExpect(MockMvcResultMatchers.status().isNotFound())
                .andExpect(MockMvcResultMatchers.jsonPath("$.error").exists());
    }
}

