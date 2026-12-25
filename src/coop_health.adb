with Ada.Exceptions;
with Sparrow.Telemetry;
with Coop_Commands; use Coop_Commands;

package body Coop_Health is

   NEW_LINE     : constant Str      := (1 => LF);
   BUFFER_SIZE  : constant          := 32_768;
   INTERVAL     : constant Duration := 2.0;
   MOUNT_EVERY  : constant          := 5;
   SECTOR       : constant          := 512;
   KIBIBYTE     : constant          := 1024;

   MOUNT_LIST : constant Str := Sparrow.Environment ("COOP_MOUNTS", Default => "/ /srv/nas");

   -------------
   -- Reading --
   -------------

   function Slurp (Path : Str) return Str is
      Result : Str (1..BUFFER_SIZE);
      Got    : Natural := 0;
      begin
         Got := Read_Part (Path, 0, Result'Address, Result'Length);
         return Result (1..Got);
      exception
         when others => return "";
      end;

   function Is_Blank (Item : Char) return Boolean is (Item = ' ' or else Item = HT);

   function Clean (Text : Str) return Str is
      Last : Natural := Text'Last;
      begin
         while Last >= Text'First and then (Is_Blank (Text (Last)) or else Text (Last) = LF or else Text (Last) = CR) loop
            Last := Last - 1;
         end loop;
         return Trim (Text (Text'First..Last), Both);
      end;

   function Word (Line : Str; Position : Positive) return Str is
      First : Positive := Line'First;
      Seen  : Natural  := 0;
      begin
         while First <= Line'Last loop
            while First <= Line'Last and then Is_Blank (Line (First)) loop
               First := First + 1;
            end loop;
            exit when First > Line'Last;
            declare
               Ended : Positive := First;
            begin
               while Ended <= Line'Last and then not Is_Blank (Line (Ended)) loop
                  Ended := Ended + 1;
               end loop;
               Seen := Seen + 1;
               if Seen = Position then return Line (First..Ended - 1); end if;
               First := Ended;
            end;
         end loop;
         return "";
      end;

   function Piece (Line : Str; Position : Positive) return Str is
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

   function Number (Text : Str) return Long is
      DOT   : constant Natural := Index (Text, ".");
      WHOLE : constant Str     := (if DOT = 0 then Text else Text (Text'First..DOT - 1));
      Value : Long             := 0;
      Valid : Boolean          := False;
      begin
         if WHOLE'Length = 0 then return 0; end if;
         Parse_Decimal (WHOLE, Value, Valid);
         return (if Valid then Value else 0);
      exception
         when others => return 0;
      end;

   function Line_Starting (Text, Key : Str) return Str is
      First : Natural := 0;
      Ended : Natural;
      begin
         if Starts_With (Text, Key) then
            First := Text'First;
         else
            First := Index (Text, NEW_LINE & Key);
            if First = 0 then return ""; end if;
            First := First + 1;
         end if;
         Ended := Index (Text, NEW_LINE, First);
         return Text (First..(if Ended = 0 then Text'Last else Ended - 1));
      end;

   function Share (Part, Whole : Long) return Natural
      is (if Whole <= 0 then 0 else Natural (Long'Min (1000, Long'Max (0, Part * 1000 / Whole))));

   procedure Push (Values : in out Series; Value : Natural) is
      begin
         Values (1..SAMPLES - 1) := Values (2..SAMPLES);
         Values (SAMPLES)        := Value;
      end;

   -------------
   -- History --
   -------------

   protected History is
      procedure Put (Item : Snapshot);
      function Get return Snapshot;
   private
      Kept : Snapshot;
   end;

   protected body History is
      procedure Put (Item : Snapshot) is
         begin
            Kept := Item;
         end;
      function Get return Snapshot is (Kept);
   end;

   function Current return Snapshot is (History.Get);

   -------------
   -- Sampler --
   -------------

   type Long_Array is array (Positive range <>) of Long;
   type Name_Array is array (Positive range <>) of Str_Unbound;

   Building      : Snapshot;
   Ticks         : Natural  := 0;
   Last_Time     : Duration := 0.0;
   Last_Total    : Long     := 0;
   Last_Idle     : Long     := 0;
   Last_Busy     : Long_Array (1..MAX_DISKS) := (others => 0);
   Last_Read     : Long_Array (1..MAX_DISKS) := (others => 0);
   Last_Write    : Long_Array (1..MAX_DISKS) := (others => 0);
   Last_Received : Long     := 0;
   Last_Sent     : Long     := 0;
   Old_Names     : Name_Array (1..MAX_CONTAINERS);
   Old_Times     : Long_Array (1..MAX_CONTAINERS) := (others => 0);
   Old_Count     : Natural  := 0;

   procedure Sample_Processor is
      TEXT  : constant Str := Slurp ("/proc/stat");
      LINE  : constant Str := Line_Starting (TEXT, "cpu ");
      Total : Long         := 0;
      begin
         for I in 2..9 loop
            Total := Total + Number (Word (LINE, I));
         end loop;
         declare
            IDLE : constant Long := Number (Word (LINE, 5)) + Number (Word (LINE, 6));
         begin
            if Last_Total > 0 then
               Push (Building.Processor, Share ((Total - Last_Total) - (IDLE - Last_Idle), Total - Last_Total));
            end if;
            Last_Total := Total;
            Last_Idle  := IDLE;
         end;
         Building.Cores := Natural'Max (1, Count (TEXT, NEW_LINE & "cpu") - Count (TEXT, NEW_LINE & "cpu "));
      end;

   procedure Sample_Memory is
      TEXT : constant Str := Slurp ("/proc/meminfo");
      function Value (Key : Str) return Long is (Number (Word (Line_Starting (TEXT, Key), 2)) * KIBIBYTE);
      begin
         Building.Memory_Total     := Value ("MemTotal:");
         Building.Memory_Available := Value ("MemAvailable:");
         Building.Memory_Cached    := Value ("Cached:") + Value ("Buffers:");
         Building.Swap_Total       := Value ("SwapTotal:");
         Building.Swap_Free        := Value ("SwapFree:");
         Push (Building.Memory, Share (Building.Memory_Total - Building.Memory_Available, Building.Memory_Total));
      end;

   function Whole_Disk (Name : Str) return Boolean is
      begin
         if Name'Length < 3 then return False; end if;
         if Starts_With (Name, "sd") or else Starts_With (Name, "vd") or else Starts_With (Name, "hd") then
            return Name (Name'Last) not in '0'..'9';
         end if;
         if Starts_With (Name, "nvme") or else Starts_With (Name, "mmcblk") then
            return Index (Name, "p") = 0;
         end if;
         return False;
      end;

   function Disk_Slot (Name : Str) return Natural is
      begin
         for I in 1..Building.Disk_Count loop
            if To_Str (Building.Disks (I).Name) = Name then return I; end if;
         end loop;
         if Building.Disk_Count = MAX_DISKS then return 0; end if;
         Building.Disk_Count                       := Building.Disk_Count + 1;
         Building.Disks (Building.Disk_Count).Name := To_Str_Unbound (Name);
         return Building.Disk_Count;
      end;

   procedure Sample_Disks (Elapsed : Long) is
      TEXT   : constant Str := Slurp ("/proc/diskstats");
      Cursor : Positive     := TEXT'First;
      begin
         while Cursor <= TEXT'Last loop
            declare
               LINE : constant Str := Slice (TEXT, Next_Line (TEXT, Cursor));
               NAME : constant Str := Word (LINE, 3);
            begin
               if Whole_Disk (NAME) then
                  declare
                     SLOT : constant Natural := Disk_Slot (NAME);
                     BUSY : constant Long    := Number (Word (LINE, 13));
                     READ : constant Long    := Number (Word (LINE, 6));
                     WROTE : constant Long   := Number (Word (LINE, 10));
                  begin
                     if SLOT > 0 then
                        if Last_Busy (SLOT) > 0 and then Elapsed > 0 then
                           Push (Building.Disks (SLOT).Active, Share (BUSY - Last_Busy (SLOT), Elapsed));
                           Building.Disks (SLOT).Read_Rate  := (READ - Last_Read (SLOT)) * SECTOR * 1000 / Elapsed;
                           Building.Disks (SLOT).Write_Rate := (WROTE - Last_Write (SLOT)) * SECTOR * 1000 / Elapsed;
                        end if;
                        Last_Busy (SLOT)  := Long'Max (1, BUSY);
                        Last_Read (SLOT)  := READ;
                        Last_Write (SLOT) := WROTE;
                     end if;
                  end;
               end if;
            end;
         end loop;
      end;

   function Default_Link return Str is
      TEXT   : constant Str := Slurp ("/proc/net/route");
      Cursor : Positive     := TEXT'First;
      begin
         while Cursor <= TEXT'Last loop
            declare
               LINE : constant Str := Slice (TEXT, Next_Line (TEXT, Cursor));
            begin
               if Word (LINE, 2) = "00000000" then return Word (LINE, 1); end if;
            end;
         end loop;
         return "";
      end;

   procedure Sample_Network (Elapsed : Long) is
      LINK : constant Str := Default_Link;
      begin
         if LINK'Length = 0 then return; end if;
         declare
            TEXT  : constant Str     := Slurp ("/proc/net/dev");
            AT_IT : constant Natural := Index (TEXT, LINK & ":");
         begin
            if AT_IT = 0 then return; end if;
            declare
               ENDED    : constant Natural := Index (TEXT, NEW_LINE, AT_IT);
               COUNTERS : constant Str     := TEXT (AT_IT + LINK'Length + 1..(if ENDED = 0 then TEXT'Last else ENDED - 1));
               RECEIVED : constant Long    := Number (Word (COUNTERS, 1));
               SENT     : constant Long    := Number (Word (COUNTERS, 9));
            begin
               if To_Str (Building.Link) = LINK and then Elapsed > 0 then
                  Push (Building.Received, Natural (Long'Min (Long (Natural'Last), Long'Max (0, (RECEIVED - Last_Received) * 8 / Elapsed))));
                  Push (Building.Sent,     Natural (Long'Min (Long (Natural'Last), Long'Max (0, (SENT - Last_Sent) * 8 / Elapsed))));
               end if;
               Building.Link       := To_Str_Unbound (LINK);
               Building.Link_Speed := Number (Clean (Slurp ("/sys/class/net/" & LINK & "/speed")));
               Last_Received       := RECEIVED;
               Last_Sent           := SENT;
            end;
         end;
      end;

   procedure Sample_Containers (Elapsed : Long) is
      Call      : Command;
      Output    : Buffer;
      Code      : Integer := 0;
      New_Names : Name_Array (1..MAX_CONTAINERS);
      New_Times : Long_Array (1..MAX_CONTAINERS) := (others => 0);
      Total     : Natural := 0;
      Cursor    : Positive;
      begin
         Add (Call, "podman");
         Add (Call, "stats");
         Add (Call, "--no-stream");
         Add (Call, "--format");
         Add (Call, "{{.Name}}|{{.CPUNano}}|{{.MemUsage}}");
         Run (Call, Output, Code);
         declare
            TEXT : constant Str := Content (Output);
         begin
            Cursor := TEXT'First;
            while Code = 0 and then Cursor <= TEXT'Last and then Total < MAX_CONTAINERS loop
               declare
                  LINE   : constant Str  := Slice (TEXT, Next_Line (TEXT, Cursor));
                  NAME   : constant Str  := Piece (LINE, 1);
                  SPENT  : constant Long := Number (Piece (LINE, 2));
                  MEMORY : constant Str  := Piece (LINE, 3);
                  SLASH  : constant Natural := Index (MEMORY, " / ");
                  Before : Long          := -1;
               begin
                  if NAME'Length > 0 and then not Ends_With (NAME, "-infra") then
                     for I in 1..Old_Count loop
                        if To_Str (Old_Names (I)) = NAME then Before := Old_Times (I); end if;
                     end loop;
                     Total                        := Total + 1;
                     New_Names (Total)            := To_Str_Unbound (NAME);
                     New_Times (Total)            := SPENT;
                     Building.Containers (Total)  :=
                        (Name   => To_Str_Unbound (if Starts_With (NAME, "systemd-")
                                                   then NAME (NAME'First + 8..NAME'Last) else NAME),
                         Load   => (if Before < 0 then 0
                                    else Share (SPENT - Before, Elapsed * 1_000_000 * Long (Building.Cores))),
                         Memory => To_Str_Unbound (if SLASH = 0 then MEMORY else MEMORY (MEMORY'First..SLASH - 1)));
                  end if;
               end;
            end loop;
         end;
         Free (Output);
         Building.Container_Count := Total;
         Old_Names                := New_Names;
         Old_Times                := New_Times;
         Old_Count                := Total;
      exception
         when Spawn_Error => Free (Output);
      end;

   procedure Sample_Mounts is
      Call   : Command;
      Output : Buffer;
      Code   : Integer := 0;
      Total  : Natural := 0;
      First  : Positive;
      Cursor : Positive;
      begin
         Add (Call, "df");
         Add (Call, "-B1");
         Add (Call, "--output=target,size,used");
         Add (Call, "--");
         First := MOUNT_LIST'First;
         for I in MOUNT_LIST'First..MOUNT_LIST'Last + 1 loop
            if I > MOUNT_LIST'Last or else MOUNT_LIST (I) = ' ' then
               if I > First then Add (Call, MOUNT_LIST (First..I - 1)); end if;
               First := I + 1;
            end if;
         end loop;
         Run (Call, Output, Code);
         declare
            TEXT : constant Str := Content (Output);
         begin
            Cursor := TEXT'First;
            while Cursor <= TEXT'Last and then Total < MAX_MOUNTS loop
               declare
                  LINE   : constant Str := Slice (TEXT, Next_Line (TEXT, Cursor));
                  TARGET : constant Str := Word (LINE, 1);
                  Repeat : Boolean      := False;
               begin
                  for I in 1..Total loop
                     if To_Str (Building.Mounts (I).Target) = TARGET then Repeat := True; end if;
                  end loop;
                  if TARGET'Length > 0 and then TARGET (TARGET'First) = '/' and then not Repeat then
                     Total                   := Total + 1;
                     Building.Mounts (Total) := (Target => To_Str_Unbound (TARGET),
                                                 Size   => Number (Word (LINE, 2)),
                                                 Used   => Number (Word (LINE, 3)));
                  end if;
               end;
            end loop;
         end;
         Free (Output);
         Building.Mount_Count := Total;
         declare
            MOUNTS : constant Str := Slurp ("/proc/mounts");
         begin
            for I in 1..Building.Disk_Count loop
               declare
                  DEVICE : constant Str := "/dev/" & To_Str (Building.Disks (I).Name);
               begin
                  for J in 1..Total loop
                     declare
                        TARGET : constant Str     := To_Str (Building.Mounts (J).Target);
                        PLACE  : constant Natural := Index (MOUNTS, " " & TARGET & " ");
                        START  : constant Natural := (if PLACE = 0 then 0
                                                      else Index (MOUNTS (MOUNTS'First..PLACE), NEW_LINE, Backward));
                     begin
                        if PLACE > 0 and then Starts_With (MOUNTS ((if START = 0 then MOUNTS'First else START + 1)..PLACE), DEVICE)
                        then
                           Building.Disks (I).Mount := To_Str_Unbound (TARGET);
                        end if;
                     end;
                  end loop;
               end;
            end loop;
         end;
      exception
         when Spawn_Error => Free (Output);
      end;

   procedure Sample_Totals is
      LOAD : constant Str := Slurp ("/proc/loadavg");
      RUN  : constant Str := Word (LOAD, 4);
      HERE : constant Natural := Index (RUN, "/");
      begin
         Building.Uptime       := Number (Word (Slurp ("/proc/uptime"), 1));
         Building.Load_Average := To_Str_Unbound (Word (LOAD, 1) & "  " & Word (LOAD, 2) & "  " & Word (LOAD, 3));
         Building.Threads      := (if HERE = 0 then 0 else Number (RUN (HERE + 1..RUN'Last)));
         Building.Temperature  := -1;
         for I in 0..9 loop
            declare
               FOLDER : constant Str := "/sys/class/hwmon/hwmon" & Trim (Image (I), Both);
               NAME   : constant Str := Clean (Slurp (FOLDER & "/name"));
            begin
               if NAME = "coretemp" or else NAME = "k10temp" or else NAME = "zenpower" or else NAME = "cpu_thermal" then
                  Building.Temperature := Number (Clean (Slurp (FOLDER & "/temp1_input")));
                  exit;
               end if;
            end;
         end loop;
      end;

   procedure Sample is
      NOW     : constant Duration := Monotonic;
      ELAPSED : constant Long     := (if Last_Time = 0.0 then 0 else Long ((NOW - Last_Time) * 1000));
      begin
         Last_Time := NOW;
         Sample_Processor;
         Sample_Memory;
         Sample_Disks (ELAPSED);
         Sample_Network (ELAPSED);
         Sample_Containers (ELAPSED);
         if Ticks mod MOUNT_EVERY = 0 then Sample_Mounts; end if;
         Sample_Totals;
         Ticks          := Ticks + 1;
         Building.Ready := Ticks > 1;
         History.Put (Building);
      end;

   task Sampler is
      entry Halt;
   end;

   task body Sampler is
      begin
         loop
            begin
               Sample;
            exception
               when Error : others =>
                  Sparrow.Telemetry.Error ("health sample failed: " & To_Str (Ada.Exceptions.Exception_Information (Error)));
            end;
            select
               accept Halt;
               exit;
            or
               delay INTERVAL;
            end select;
         end loop;
      end;

   procedure Stop is
      begin
         select
            Sampler.Halt;
         or
            delay INTERVAL * 2;
         end select;
      exception
         when Tasking_Error => null;
      end;

   ----------------
   -- Formatting --
   ----------------

   function Peak (Values : Series) return Natural is
      Result : Natural := 0;
      begin
         for Value of Values loop
            Result := Natural'Max (Result, Value);
         end loop;
         return Result;
      end;

   function Level (Value : Long; Scale : Long) return Natural
      is (if Scale <= 0 then 0 else Natural (Long'Min (100, Long'Max (0, Value * 100 / Scale))));

   function Points (Values : Series; Scale : Long) return Str is
      Result : Str_Unbound;
      begin
         for I in Values'Range loop
            Append (Result, Trim (Image ((I - 1) * STEP), Both) & ","
                            & Trim (Image (100 - Level (Long (Values (I)), Scale)), Both) & " ");
         end loop;
         return To_Str (Result);
      end;

   function Scale_Of (Peak_Value : Long) return Long is
      Result : Long := 100;
      begin
         loop
            for Factor of Long_Array'(1, 2, 5) loop
               if Result * Factor >= Peak_Value + Peak_Value / 10 then return Result * Factor; end if;
            end loop;
            Result := Result * 10;
         end loop;
      end;

   function Tenths (Value : Long; Unit : Str) return Str
      is (Trim (Image (Value / 10), Both) & "." & Trim (Image (Value mod 10), Both) & " " & Unit);

   function Percent (Per_Mille : Natural) return Str is (Tenths (Long (Per_Mille), "%"));

   function Bytes (Amount : Long) return Str is
      TERA : constant Long := Long (KIBIBYTE) ** 4;
      GIGA : constant Long := Long (KIBIBYTE) ** 3;
      MEGA : constant Long := Long (KIBIBYTE) ** 2;
      begin
         if Amount >= TERA then return Tenths (Amount / (TERA / 10), "TB"); end if;
         if Amount >= GIGA then return Tenths (Amount * 10 / GIGA, "GB"); end if;
         if Amount >= MEGA then return Tenths (Amount * 10 / MEGA, "MB"); end if;
         if Amount >= KIBIBYTE then return Tenths (Amount * 10 / KIBIBYTE, "KB"); end if;
         return Trim (Image (Long'Max (0, Amount)), Both) & " B";
      end;

   function Bits (Kilobits : Long) return Str is
      begin
         if Kilobits >= 1_000_000 then return Tenths (Kilobits / 100_000, "Gbps"); end if;
         if Kilobits >= 1_000 then return Tenths (Kilobits / 100, "Mbps"); end if;
         return Trim (Image (Long'Max (0, Kilobits)), Both) & " kbps";
      end;

   function Duration_Image (Seconds : Long) return Str is
      DAYS    : constant Long := Seconds / 86_400;
      HOURS   : constant Long := Seconds mod 86_400 / 3_600;
      MINUTES : constant Long := Seconds mod 3_600 / 60;
      function Two (Value : Long) return Str is
         (if Value < 10 then "0" & Trim (Image (Value), Both) else Trim (Image (Value), Both));
      begin
         return (if DAYS = 0 then "" else Trim (Image (DAYS), Both) & (if DAYS = 1 then " day, " else " days, "))
                & Trim (Image (HOURS), Both) & ":" & Two (MINUTES) & ":" & Two (Seconds mod 60);
      end;

end;
