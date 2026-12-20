package com.example.classguard.dto;

import lombok.AllArgsConstructor;
import lombok.Data;
import lombok.NoArgsConstructor;

/** 指令下发前持久化的审计信息，用于补全回执及服务重启后的迟到回执。 */
@Data
@NoArgsConstructor
@AllArgsConstructor
public class CmdContext {
    private String cmdId;
    private String classroomId;
    private String deviceId;
    private String command;
    private String issuedBy;
}
