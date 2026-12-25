with Sparrow;      use Sparrow;
with Sparrow.Http; use Sparrow.Http;

package Coop_Pages is

   MAX_MESSAGE : constant := 4_000;

   procedure Load_Views (Directory : Str);
   function  Signed     (Action : not null Handler) return Route_Handler;
   function  Client_Key (Request : Http_Request)    return Str;
   procedure Login_Form (Request : Http_Request; Response : in out Http_Response);
   procedure Login      (Request : Http_Request; Response : in out Http_Response);
   procedure Logout     (Request : Http_Request; Response : in out Http_Response);

   procedure Index      (Request : Http_Request; Response : in out Http_Response);
   procedure New_Unit   (Request : Http_Request; Response : in out Http_Response);
   procedure Create     (Request : Http_Request; Response : in out Http_Response);
   procedure Show       (Request : Http_Request; Response : in out Http_Response);
   procedure Save       (Request : Http_Request; Response : in out Http_Response);
   procedure Act        (Request : Http_Request; Response : in out Http_Response);

   procedure Unit_Rows   (Request : Http_Request; Response : in out Http_Response);
   procedure Unit_Status (Request : Http_Request; Response : in out Http_Response);
   procedure Unit_Logs   (Request : Http_Request; Response : in out Http_Response);

   procedure Secrets_Page  (Request : Http_Request; Response : in out Http_Response);
   procedure Secret_Save   (Request : Http_Request; Response : in out Http_Response);
   procedure Secret_Delete (Request : Http_Request; Response : in out Http_Response);

   procedure Sites_Page       (Request : Http_Request; Response : in out Http_Response);
   procedure Site_Save        (Request : Http_Request; Response : in out Http_Response);
   procedure Site_Delete      (Request : Http_Request; Response : in out Http_Response);
   procedure Root_Certificate (Request : Http_Request; Response : in out Http_Response);

   procedure Health_Page     (Request : Http_Request; Response : in out Http_Response);
   procedure Health_Fragment (Request : Http_Request; Response : in out Http_Response);

   procedure Assistant_History (Request : Http_Request; Response : in out Http_Response);
   procedure Assistant_Say     (Request : Http_Request; Response : in out Http_Response);
   procedure Assistant_Answer  (Request : Http_Request; Response : in out Http_Response);
   procedure Assistant_Reset   (Request : Http_Request; Response : in out Http_Response);

end;
