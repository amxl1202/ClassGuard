package com.example.classguard.mapper;

import com.example.classguard.dto.CmdContext;
import org.apache.ibatis.annotations.Insert;
import org.apache.ibatis.annotations.Mapper;
import org.apache.ibatis.annotations.Param;
import org.apache.ibatis.annotations.Select;
import org.apache.ibatis.annotations.Update;

@Mapper
public interface CommandDispatchMapper {
    @Insert("INSERT INTO command_dispatches (cmd_id, classroom_id, device_id, command, issued_by) " +
            "VALUES (#{cmdId}, #{classroomId}, #{deviceId}, #{command}, #{issuedBy})")
    int insert(CmdContext context);

    @Select("SELECT cmd_id, classroom_id, device_id, command, issued_by FROM command_dispatches " +
            "WHERE cmd_id=#{cmdId} AND completed_at IS NULL")
    CmdContext findPending(@Param("cmdId") String cmdId);

    @Update("UPDATE command_dispatches SET completed_at=CURRENT_TIMESTAMP WHERE cmd_id=#{cmdId} " +
            "AND completed_at IS NULL")
    int markCompleted(@Param("cmdId") String cmdId);
}
