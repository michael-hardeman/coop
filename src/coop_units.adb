with Ada.Exceptions;
with Coop_Commands; use Coop_Commands;

package body Coop_Units is

   UNITS_DIRECTORY : constant Str :=
      Sparrow.Environment ("COOP_UNITS", Default => Sparrow.Environment ("HOME") & "/.config/containers/systemd");

   QUADLET : constant Str :=
      Sparrow.Environment ("COOP_QUADLET", Default => "/usr/libexec/podman/quadlet");

   ROOT : constant Str := Sparrow.Environment ("COOP_ROOT", Default => "");

   VOLUMES : constant Str := (if Sparrow.Environment ("COOP_VOLUMES", Default => "")'Length > 0 then "${COOP_VOLUMES}" else "%h/volumes");

   function Parent (Path : Str) return Str
      is (if Index (Path, "/", Backward) > Path'First then Path (Path'First..Index (Path, "/", Backward) - 1) else "");

   HOME_FOLDER   : constant Str := Sparrow.Environment ("HOME");
   VOLUME_FOLDER : constant Str := Sparrow.Environment ("COOP_VOLUMES", Default => "");
   DATA_FOLDER   : constant Str := Sparrow.Environment ("COOP_DATA", Default => Parent (ROOT));

   ---------------
   -- Directory --
   ---------------

   function Directory return Str is (UNITS_DIRECTORY);

   function Path_Of (File_Name : Str) return Str is (Compose (UNITS_DIRECTORY, File_Name));

   -----------
   -- Kinds --
   -----------

   function Extension (Kind : Unit_Kind) return Str
      is (case Kind is
            when Container_Unit => "container",
            when Pod_Unit       => "pod",
            when Network_Unit   => "network",
            when Volume_Unit    => "volume",
            when Kube_Unit      => "kube",
            when Image_Unit     => "image",
            when Build_Unit     => "build");

   function Service_Suffix (Kind : Unit_Kind) return Str
      is (case Kind is
            when Container_Unit | Kube_Unit => "",
            when Pod_Unit                   => "-pod",
            when Network_Unit               => "-network",
            when Volume_Unit                => "-volume",
            when Image_Unit                 => "-image",
            when Build_Unit                 => "-build");

   function Has_Kind (File_Name : Str) return Boolean is
      begin
         for Kind in Unit_Kind loop
            if Ends_With (File_Name, "." & Extension (Kind)) then return True; end if;
         end loop;
         return False;
      end;

   function Kind_Of (File_Name : Str) return Unit_Kind is
      begin
         for Kind in Unit_Kind loop
            if Ends_With (File_Name, "." & Extension (Kind)) then return Kind; end if;
         end loop;
         raise Unit_Error with "no unit kind";
      end;

   function Base_Of (File_Name : Str) return Str
      is (File_Name (File_Name'First..File_Name'Last - Extension (Kind_Of (File_Name))'Length - 1));

   -----------
   -- Names --
   -----------

   function Valid_Base (Base : Str) return Boolean is
      begin
         if Base'Length not in 1..MAX_BASE_SIZE or else not Is_Alphanumeric (Base (Base'First)) then
            return False;
         end if;
         for Item of Base loop
            if not (Is_Alphanumeric (Item) or Item in '_' | '-' | '.') then return False; end if;
         end loop;
         return True;
      end;

   function Valid_Name (File_Name : Str) return Boolean
      is (Has_Kind (File_Name) and then Valid_Base (Base_Of (File_Name)));

   function Service_Of (File_Name : Str) return Str
      is (Base_Of (File_Name) & Service_Suffix (Kind_Of (File_Name)) & ".service");

   function Unit_Exists (File_Name : Str) return Boolean
      is (Valid_Name (File_Name) and then Is_File (Path_Of (File_Name)));

   function Files_In (Directory : Str; Units_Only : Boolean) return Name_List is
      LISTING : constant Str := (if Is_Directory (Directory) then File_Names (Directory) else "");
      Result  : Name_List (1..Count (LISTING, (1 => NUL)));
      Total   : Natural  := 0;
      First   : Positive := LISTING'First;
      Held    : Str_Unbound;
      Place   : Natural  := 0;
      begin
         for I in LISTING'Range loop
            if LISTING (I) = NUL then
               if I > First and then (not Units_Only or else Valid_Name (LISTING (First..I - 1))) then
                  Total          := Total + 1;
                  Result (Total) := To_Str_Unbound (LISTING (First..I - 1));
               end if;
               First := I + 1;
            end if;
         end loop;
         for I in 2..Total loop
            Held  := Result (I);
            Place := I - 1;
            while Place >= 1 and then Held < Result (Place) loop
               Result (Place + 1) := Result (Place);
               Place              := Place - 1;
            end loop;
            Result (Place + 1) := Held;
         end loop;
         return Result (1..Total);
      end;

   function Names return Name_List is (Files_In (UNITS_DIRECTORY, Units_Only => True));

   -----------
   -- Files --
   -----------

   function Read (File_Name : Str) return Str is
      PATH : constant Str  := Path_Of (File_Name);
      SIZE : constant Long := Sparrow.Size (PATH);
      begin
         if SIZE > MAX_UNIT_SIZE then raise Unit_Error with "unit file too large"; end if;
         declare
            Result : Str (1..Natural (SIZE));
            GOT    : constant Natural := Read_Part (PATH, 0, Result'Address, Result'Length);
         begin
            return Result (1..GOT);
         end;
      end;

   procedure Write_Path (Path, Content : Str) is
      File : File_Handle := Create_File (Path);
      begin
         Write_File (File, Content);
         Close_File (File);
      end;

   function Inside (Path, Base : Str) return Boolean is (Base'Length > 0 and then Starts_With (Path, Base & "/"));

   function Expanded (Path : Str) return Str is
      begin
         if Starts_With (Path, "%h/") then
            return HOME_FOLDER & Path (Path'First + 2..Path'Last);
         elsif Starts_With (Path, "${COOP_VOLUMES}/") and VOLUME_FOLDER'Length > 0 then
            return VOLUME_FOLDER & Path (Path'First + 15..Path'Last);
         elsif Starts_With (Path, "${COOP_ROOT}/") and ROOT'Length > 0 then
            return ROOT & Path (Path'First + 12..Path'Last);
         end if;
         return Path;
      end;

   function Host_Path (Line : Str) return Str is
      KEY : constant Str := "Volume=";
      begin
         if not Starts_With (Line, KEY) then
            return "";
         end if;
         declare
            REST  : constant Str     := Line (Line'First + KEY'Length..Line'Last);
            COLON : constant Natural := Index (REST, ":");
            PATH  : constant Str     := Expanded (if COLON = 0 then REST else REST (REST'First..COLON - 1));
         begin
            return (if PATH'Length > 1 and then PATH (PATH'First) = '/' and then Index (PATH, "..") = 0 then PATH else "");
         end;
      end;

   function Creatable (Path : Str) return Boolean is
      begin
         if Inside (Path, HOME_FOLDER) or else Inside (Path, VOLUME_FOLDER) then
            return True;
         elsif not Inside (Path, DATA_FOLDER) then
            return False;
         end if;
         declare
            REST  : constant Str     := Path (Path'First + DATA_FOLDER'Length + 1..Path'Last);
            SLASH : constant Natural := Index (REST, "/");
         begin
            return SLASH > REST'First and then Is_Directory (DATA_FOLDER & "/" & REST (REST'First..SLASH - 1));
         end;
      end;

   procedure Prepare_Volumes (Content : Str; Missing : in out Str_Unbound) is
      Cursor : Positive := Content'First;
      begin
         while Cursor <= Content'Last loop
            declare
               PATH   : constant Str := Host_Path (Trim (Slice (Content, Next_Line (Content, Cursor)), Both));
               Reason : Str_Unbound  := To_Str_Unbound (PATH);
            begin
               if PATH'Length > 0 and then not Exists (PATH) then
                  if Creatable (PATH) then
                     begin
                        Create_Path (PATH);
                     exception
                        when Error : Use_Error =>
                           Reason := To_Str_Unbound (To_Str (Ada.Exceptions.Exception_Message (Error)));
                     end;
                  end if;
                  if not Exists (PATH) then
                     Append (Missing, Str'(if Length (Missing) > 0 then "; " else "") & To_Str (Reason));
                  end if;
               end if;
            end;
         end loop;
      end;

   function Missing_Folders (Content : Str) return Str is
      Missing : Str_Unbound;
      begin
         Prepare_Volumes (Content, Missing);
         return To_Str (Missing);
      end;

   procedure Write (File_Name, Content : Str) is
      TEMPORARY : constant Str := Compose (UNITS_DIRECTORY, "." & File_Name & ".tmp");
      Ignored   : Str_Unbound;
      begin
         Create_Path (UNITS_DIRECTORY);
         Write_Path (TEMPORARY, Content);
         if not Rename (TEMPORARY, Path_Of (File_Name)) then
            Delete_File (TEMPORARY);
            raise Unit_Error with "cannot replace " & To_String (File_Name);
         end if;
         Prepare_Volumes (Content, Ignored);
      end;

   procedure Remove (File_Name : Str) is
      begin
         Delete_File (Path_Of (File_Name));
      end;

   function Normalize (Content : Str) return Str is
      Result : Str (1..Content'Length + 1);
      Last   : Natural := 0;
      begin
         for Item of Content loop
            if Item /= CR then
               Last          := Last + 1;
               Result (Last) := Item;
            end if;
         end loop;
         if Last > 0 and then Result (Last) /= LF then
            Last          := Last + 1;
            Result (Last) := LF;
         end if;
         return Result (1..Last);
      end;

   --------------
   -- Systemd --
   --------------

   procedure Systemctl (Action, Unit : Str; Output : in out Buffer; Succeeded : in out Boolean; No_Block : Boolean := False) is
      Call : Command;
      Code : Integer := 0;
      begin
         Add (Call, "systemctl");
         Add (Call, "--user");
         if No_Block then Add (Call, "--no-block"); end if;
         Add (Call, Action);
         if Unit'Length > 0 then
            Add (Call, "--");
            Add (Call, Unit);
         end if;
         Run (Call, Output, Code);
         Succeeded := Code = 0;
      end;

   procedure Reload (Output : in out Buffer; Succeeded : in out Boolean) is
      begin
         Systemctl ("daemon-reload", "", Output, Succeeded);
      end;

   procedure Control (Action, File_Name : Str; Output : in out Buffer; Succeeded : in out Boolean) is
      begin
         if Action /= "stop" then
            Systemctl ("reset-failed", Service_Of (File_Name), Output, Succeeded);
            Clear (Output);
         end if;
         Systemctl (Action, Service_Of (File_Name), Output, Succeeded, No_Block => Action /= "stop");
      end;

   procedure Logs (File_Name : Str; Output : in out Buffer) is
      Call : Command;
      Code : Integer := 0;
      begin
         Add (Call, "journalctl");
         Add (Call, "--user");
         Add (Call, "--unit=" & Service_Of (File_Name));
         Add (Call, "--lines=" & Trim (Image (Integer'(LOG_LINES)), Both));
         Add (Call, "--no-pager");
         Add (Call, "--output=short-iso");
         Run (Call, Output, Code);
      end;

   procedure Set_Property (State : in out Unit_State; Line : Str) is
      EQUALS : constant Natural := Index (Line, "=");
      begin
         if EQUALS = 0 then return; end if;
         declare
            KEY   : constant Str := Line (Line'First..EQUALS - 1);
            VALUE : constant Str := Line (EQUALS + 1..Line'Last);
         begin
            if    KEY = "LoadState"            then State.Load     := To_Str_Unbound (VALUE);
            elsif KEY = "ActiveState"          then State.Active   := To_Str_Unbound (VALUE);
            elsif KEY = "SubState"             then State.Sub      := To_Str_Unbound (VALUE);
            elsif KEY = "Result"               then State.Result   := To_Str_Unbound (VALUE);
            elsif KEY = "NRestarts"            then State.Restarts := To_Str_Unbound (VALUE);
            elsif KEY = "ActiveEnterTimestamp" then State.Since    := To_Str_Unbound (VALUE);
            elsif KEY = "ExecMainStatus"       then State.Exit_Code := To_Str_Unbound (VALUE);
            end if;
         end;
      end;

   function Field (Line : Str; Position : Positive) return Str is
      First : Positive := Line'First;
      Ended : Natural;
      begin
         for Skipped in 2..Position loop
            Ended := Index (Line, "|", First);
            if Ended = 0 then return ""; end if;
            First := Ended + 1;
         end loop;
         if First > Line'Last then return ""; end if;
         Ended := Index (Line, "|", First);
         return (if Ended = 0 then Line (First..Line'Last) else Line (First..Ended - 1));
      end;

   function Reason_Of (Error : Ada.Exceptions.Exception_Occurrence) return Str is
      NAME    : constant Str := To_Str (Ada.Exceptions.Exception_Name (Error));
      MESSAGE : constant Str := To_Str (Ada.Exceptions.Exception_Message (Error));
      begin
         return (if MESSAGE'Length = 0 then NAME else NAME & ": " & MESSAGE);
      end;

   function Shorten (Text : Str) return Str
      is (if Text'Length <= REASON_SIZE then Text else Text (Text'First..Text'First + REASON_SIZE - 1) & "...");

   procedure Mark (Result : in out State_List; Problem : Str) is
      begin
         for State of Result loop
            if Length (State.Problem) = 0 then State.Problem := To_Str_Unbound (Problem); end if;
         end loop;
      end;

   procedure Add_Services (Units : Name_List; Result : in out State_List) is
      Call    : Command;
      Output  : Buffer;
      Code    : Integer := 0;
      Current : Positive;
      Cursor  : Positive;
      begin
         Add (Call, "systemctl");
         Add (Call, "--user");
         Add (Call, "show");
         Add (Call, "--property=LoadState,ActiveState,SubState,Result,NRestarts,ActiveEnterTimestamp,ExecMainStatus");
         Add (Call, "--");
         for Unit of Units loop
            Add (Call, Service_Of (To_Str (Unit)));
         end loop;
         Run (Call, Output, Code);
         declare
            TEXT : constant Str := Content (Output);
         begin
            Current := Result'First;
            Cursor  := TEXT'First;
            while Cursor <= TEXT'Last and Current <= Result'Last loop
               declare
                  LINE : constant Str := Slice (TEXT, Next_Line (TEXT, Cursor));
               begin
                  if LINE'Length = 0 then
                     Current := Current + 1;
                  else
                     Set_Property (Result (Current), LINE);
                  end if;
               exception
                  when Error : others =>
                     Result (Current).Problem := To_Str_Unbound ("Coop could not read the line """ & Shorten (LINE)
                                                                & """ from systemctl: " & Reason_Of (Error));
               end;
            end loop;
         end;
         Free (Output);
      exception
         when Error : others =>
            Free (Output);
            Mark (Result, "Coop could not read the service states from systemctl: " & Reason_Of (Error));
      end;

   procedure Add_Containers (Units : Name_List; Result : in out State_List) is
      Call   : Command;
      Output : Buffer;
      Code   : Integer := 0;
      Cursor : Positive;
      begin
         Add (Call, "podman");
         Add (Call, "ps");
         Add (Call, "--all");
         Add (Call, "--format");
         Add (Call, "{{.Label ""PODMAN_SYSTEMD_UNIT""}}|{{.State}}|{{.Status}}|{{.Ports}}");
         Run (Call, Output, Code);
         declare
            TEXT : constant Str := Content (Output);
         begin
            Cursor := TEXT'First;
            while Code = 0 and then Cursor <= TEXT'Last loop
               declare
                  LINE : constant Str := Slice (TEXT, Next_Line (TEXT, Cursor));
               begin
                  for I in Units'Range loop
                     if Field (LINE, 1) = Service_Of (To_Str (Units (I))) then
                        Result (I).Container := To_Str_Unbound (Field (LINE, 2));
                        Result (I).Status    := To_Str_Unbound (Field (LINE, 3));
                        Result (I).Ports     := To_Str_Unbound (Field (LINE, 4));
                     end if;
                  end loop;
               exception
                  when Error : others =>
                     Mark (Result, "Coop could not read the line """ & Shorten (LINE) & """ from podman ps: "
                                   & Reason_Of (Error));
               end;
            end loop;
         end;
         Free (Output);
      exception
         when Spawn_Error => Free (Output);
         when Error : others =>
            Free (Output);
            Mark (Result, "Coop could not read the container states from podman: " & Reason_Of (Error));
      end;

   function Failure_Of (File_Name : Str) return Str is
      Call   : Command;
      Output : Buffer;
      Code   : Integer := 0;
      Strong : Str_Unbound;
      Weak   : Str_Unbound;
      Cursor : Positive;
      begin
         Add (Call, "journalctl");
         Add (Call, "--user");
         Add (Call, "--unit=" & Service_Of (File_Name));
         Add (Call, "--lines=" & Trim (Image (Integer'(REASON_LINES)), Both));
         Add (Call, "--no-pager");
         Add (Call, "--output=cat");
         Run (Call, Output, Code);
         declare
            TEXT : constant Str := Content (Output);
         begin
            Cursor := TEXT'First;
            while Cursor <= TEXT'Last loop
               declare
                  LINE  : constant Str := Trim (Slice (TEXT, Next_Line (TEXT, Cursor)), Both);
                  LOWER : constant Str := To_Lower (LINE);
               begin
                  if Starts_With (LOWER, "error") then
                     Strong := To_Str_Unbound (LINE);
                  elsif Index (LOWER, "error") > 0 and then Index (LOWER, "failed with result") = 0 then
                     Weak := To_Str_Unbound (LINE);
                  end if;
               end;
            end loop;
         end;
         Free (Output);
         return Shorten (To_Str (if Length (Strong) > 0 then Strong else Weak));
      exception
         when others =>
            Free (Output);
            return "";
      end;

   function Troubled (State : Unit_State) return Boolean is (Length (State.Problem) > 0);

   function Lamp_Of (State : Unit_State) return Lamp is
      ACTIVE : constant Str := To_Str (State.Active);
      begin
         if Troubled (State) or else ACTIVE = "failed"
            or else (ACTIVE /= "active" and then To_Str (State.Sub) = "auto-restart")
         then
            return Lamp_Bad;
         elsif ACTIVE = "activating" or else ACTIVE = "deactivating" or else ACTIVE = "reloading" then
            return Lamp_Busy;
         elsif ACTIVE = "active" then
            return (if Length (State.Container) = 0 or else To_Str (State.Container) = "running" then Lamp_On
                    else Lamp_Busy);
         end if;
         return Lamp_Off;
      end;

   function Describe (State : Unit_State) return Str is
      ACTIVE : constant Str := To_Str (State.Active);
      SUB    : constant Str := To_Str (State.Sub);
      begin
         if Length (State.Load) = 0 then return "unknown"; end if;
         if To_Str (State.Load) = "not-found" then return "not generated"; end if;
         if ACTIVE = "activating" and then SUB = "auto-restart" then return "restarting after a failure"; end if;
         if ACTIVE = "activating" and then SUB = "start-pre" then return "preparing (pulling the image?)"; end if;
         if ACTIVE = "failed" and then To_Str (State.Result) = "exit-code" then
            return "failed (exited with status " & To_Str (State.Exit_Code) & ")";
         end if;
         if ACTIVE = "failed" then return "failed (" & To_Str (State.Result) & ")"; end if;
         return ACTIVE & " (" & SUB & ")";
      end;

   function States (Units : Name_List) return State_List is
      Result : State_List (Units'Range);
      begin
         if Units'Length = 0 then return Result; end if;
         Add_Services (Units, Result);
         Add_Containers (Units, Result);
         for I in Result'Range loop
            if not Troubled (Result (I)) and then Lamp_Of (Result (I)) = Lamp_Bad then
               Result (I).Problem := To_Str_Unbound (Failure_Of (To_Str (Units (I))));
            end if;
         end loop;
         return Result;
      end;

   -------------
   -- Quadlet --
   -------------

   procedure Check (File_Name, Content, Scratch : Str; Output : in out Buffer; Valid : in out Boolean) is
      Call : Command;
      Code : Integer := 0;
      begin
         Valid := True;
         if not Sparrow.Exists (QUADLET) then return; end if;
         if Is_Directory (Scratch) then
            for Name of Files_In (Scratch, Units_Only => False) loop
               Delete_File (Compose (Scratch, To_Str (Name)));
            end loop;
         else
            Create_Path (Scratch);
         end if;
         for Name of Names loop
            if To_Str (Name) /= File_Name then
               Copy_File (Path_Of (To_Str (Name)), Compose (Scratch, To_Str (Name)));
            end if;
         end loop;
         Write_Path (Compose (Scratch, File_Name), Content);
         Add (Call, "env");
         Add (Call, "QUADLET_UNIT_DIRS=" & Scratch);
         Add (Call, QUADLET);
         Add (Call, "-user");
         Add (Call, "-dryrun");
         Run (Call, Output, Code);
         Valid := Code = 0;
      end;

   ---------------
   -- Skeletons --
   ---------------

   function Skeleton (Base : Str; Kind : Unit_Kind) return Str is
      DESCRIPTION : constant Str := "[Unit]" & LF & "Description=" & Base & LF
                                    & (if ROOT'Length > 0 then "RequiresMountsFor=" & ROOT & LF else "") & LF;
      INSTALL     : constant Str := LF & "[Install]" & LF & "WantedBy=default.target" & LF;
      begin
         case Kind is
            when Container_Unit =>
               return "[Unit]" & LF & "Description=" & Base & LF
                      & (if ROOT'Length > 0 then "RequiresMountsFor=" & ROOT & LF else "")
                      & "# The tag the units page watches for newer images, such as latest or a major version." & LF
                      & "X-Coop-Track=latest" & LF & LF
                      & "[Container]" & LF
                      & "# Pinned by digest, and updated by hand after reading the release notes. Find the digest"
                      & LF
                      & "# with Clippy's inspect_image, or skopeo inspect docker://IMAGE:TAG." & LF
                      & "Image=docker.io/library/" & Base & ":TAG@sha256:DIGEST" & LF
                      & "ContainerName=" & Base & LF
                      & "#PublishPort=8080:80" & LF
                      & "#Volume=" & VOLUMES & "/" & Base & ":/data" & LF
                      & "#Environment=KEY=value" & LF
                      & LF
                      & "[Service]" & LF
                      & "Restart=always" & LF
                      & "TimeoutStartSec=900" & LF
                      & INSTALL;
            when Pod_Unit =>
               return DESCRIPTION & "[Pod]" & LF & "PodName=" & Base & LF & "#PublishPort=8080:80" & LF & INSTALL;
            when Network_Unit =>
               return DESCRIPTION & "[Network]" & LF & "NetworkName=" & Base & LF;
            when Volume_Unit =>
               return DESCRIPTION & "[Volume]" & LF & "VolumeName=" & Base & LF;
            when Kube_Unit =>
               return DESCRIPTION & "[Kube]" & LF & "Yaml=" & Base & ".yaml" & LF & INSTALL;
            when Image_Unit =>
               return DESCRIPTION & "[Image]" & LF & "Image=docker.io/library/" & Base & ":latest" & LF;
            when Build_Unit =>
               return DESCRIPTION & "[Build]" & LF & "ImageTag=localhost/" & Base & LF & "SetWorkingDirectory=unit" & LF;
         end case;
      end;

end;
