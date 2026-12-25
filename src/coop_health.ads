with Sparrow; use Sparrow;

package Coop_Health is

   SAMPLES        : constant := 60;
   STEP           : constant := 5;
   MAX_DISKS      : constant := 6;
   MAX_MOUNTS     : constant := 6;
   MAX_CONTAINERS : constant := 48;
   GRAPH_WIDTH    : constant := (SAMPLES - 1) * STEP;

   type Series is array (1..SAMPLES) of Natural;

   type Disk_Info is record
         Name       : Str_Unbound;
         Mount      : Str_Unbound;
         Active     : Series := (others => 0);
         Read_Rate  : Long   := 0;
         Write_Rate : Long   := 0;
      end record;

   type Mount_Info is record
         Target : Str_Unbound;
         Size   : Long := 0;
         Used   : Long := 0;
      end record;

   type Container_Info is record
         Name   : Str_Unbound;
         Load   : Natural := 0;
         Memory : Str_Unbound;
      end record;

   type Disk_Array      is array (1..MAX_DISKS)      of Disk_Info;
   type Mount_Array     is array (1..MAX_MOUNTS)     of Mount_Info;
   type Container_Array is array (1..MAX_CONTAINERS) of Container_Info;

   type Snapshot is record
         Ready            : Boolean := False;
         Processor        : Series  := (others => 0);
         Memory           : Series  := (others => 0);
         Received         : Series  := (others => 0);
         Sent             : Series  := (others => 0);
         Cores            : Natural := 1;
         Memory_Total     : Long    := 0;
         Memory_Available : Long    := 0;
         Memory_Cached    : Long    := 0;
         Swap_Total       : Long    := 0;
         Swap_Free        : Long    := 0;
         Link             : Str_Unbound;
         Link_Speed       : Long    := 0;
         Disks            : Disk_Array;
         Disk_Count       : Natural := 0;
         Mounts           : Mount_Array;
         Mount_Count      : Natural := 0;
         Containers       : Container_Array;
         Container_Count  : Natural := 0;
         Uptime           : Long    := 0;
         Load_Average     : Str_Unbound;
         Threads          : Long    := 0;
         Temperature      : Long    := -1;
      end record;

   function Current return Snapshot;
   procedure Stop;

   function Latest   (Values : Series)                return Natural is (Values (SAMPLES));
   function Peak     (Values : Series)                return Natural;
   function Points   (Values : Series; Scale : Long)  return Str;
   function Level    (Value : Long; Scale : Long)     return Natural;
   function Scale_Of (Peak_Value : Long)              return Long;
   function Percent  (Per_Mille : Natural)            return Str;
   function Bytes    (Amount : Long)                  return Str;
   function Bits     (Kilobits : Long)                return Str;
   function Duration_Image (Seconds : Long)           return Str;

end;
