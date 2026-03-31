/*Drops the tables if they already exist, to make resetting easier. */
DROP TABLE IF EXISTS act CASCADE;
DROP TABLE IF EXISTS gig CASCADE;
DROP TABLE IF EXISTS act_gig CASCADE;
DROP TABLE IF EXISTS gig_ticket CASCADE;
DROP TABLE IF EXISTS venue CASCADE;
DROP TABLE IF EXISTS ticket CASCADE;

/*Sets actID to be primary key as it is the only truly unique value.
actname is still defined as unique, requiring the unique keyword.
standardfee is money which cannot be negative. */
CREATE TABLE act(
    actID SERIAL NOT NULL PRIMARY KEY,
    actname VARCHAR(100) NOT NULL UNIQUE,
    genre VARCHAR(10) NOT NULL,
    standardfee INTEGER NOT NULL CHECK (standardfee>=0) 
);

/*Sets venueID to be primary key as it is the only truly unique value.
venuename is still defined as unique, requiring the unique keyword.
hirecost is money which cannot be negative. */
CREATE TABLE venue(
    venueid SERIAL NOT NULL PRIMARY KEY,
    venuename VARCHAR(100) NOT NULL UNIQUE,
    hirecost INTEGER NOT NULL CHECK (hirecost>=0),
    capacity INTEGER NOT NULL 
);

/*Sets gigID to be primary key as it is the only truly unique value.
References venueid as a foreign key.
gigstatus can only be two tates of 'GoingAhead' and 'Cancelled', enforced by the constraint. */
CREATE TABLE gig(
    gigID SERIAL NOT NULL PRIMARY KEY,
    venueid INTEGER NOT NULL REFERENCES venue(venueid),
    gigtitle VARCHAR(100) NOT NULL,
    gigdate TIMESTAMP NOT NULL,
    gigstatus VARCHAR(10) NOT NULL
    CONSTRAINT gigstatus_value CHECK (gigstatus='Cancelled' OR gigstatus='GoingAhead')
);

/*Sets primary key to be a composite key of actID, gigID and the ontime.
This is because acts can perform multiple times throughout a gig, so to distinguish them inside of that gig it requires ontime.
actid and gigid reference act and gig respectively, seperating those two tables by a one to many, many to one relationship.
actfee also is money, so not negative. */
CREATE TABLE act_gig(
    actID INTEGER NOT NULL REFERENCES act(actID),
    gigID INTEGER NOT NULL REFERENCES gig(gigID),
    actfee INTEGER NOT NULL CHECK (actfee>=0),
    ontime TIMESTAMP NOT NULL,
    duration INTEGER NOT NULL,
    PRIMARY KEY (actID, gigID, ontime)
);

/*A primary key combination of the gigID and pricetype, as each gig has a price for a specific price type.
Obviously references the gig that this ticket links to through a foreign key.
Once more money cannot be negative. */
CREATE TABLE gig_ticket(
    gigID INTEGER NOT NULL REFERENCES gig(gigID),
    pricetype VARCHAR(2) NOT NULL,
    price INTEGER NOT NULL CHECK (price>=0),
    PRIMARY KEY (gigID, pricetype)
);

/*Sets a ticketid to be primary key, as customers can purchase multiple tickets, so despite the email being unique, it will appear multiple times.
Refereces gig with gigid as foreign key, to associate buying a ticket with a specific gig.
and yes you can't spend negative money.*/
CREATE TABLE ticket(
    ticketid SERIAL NOT NULL PRIMARY KEY,
    gigID INTEGER NOT NULL REFERENCES gig(gigID),
    pricetype VARCHAR(2) NOT NULL,
    cost INTEGER NOT NULL CHECK (cost>=0),
    customername VARCHAR(100) NOT NULL,
    customeremail VARCHAR(100) NOT NULL
);

/*This view is a useful tool that is helpful for several calls later.
This collects all of the headline acts of every gig.
It does this by collecting all actids which are playing last in a gig, then by taking the maximum ontime of those entries (to accomodate for multiple acts per gig). */
create or replace view headlines as select actname, gigid, max(ontime) 
                                    from (select * 
                                          from act natural join act_gig natural join gig 
                                          where gig.gigstatus = 'GoingAhead' AND act.actid = (SELECT actid 
                                                                                              FROM act_gig 
                                                                                              WHERE act_gig.gigid = gig.gigid 
                                                                                              ORDER BY act_gig.ontime DESC LIMIT 1)
                                         ) AS temp1 group by actname, gigid;

/*This view is also a useful tool, doing the opposite of the above, taking all of the first acts of a gig.
This is achieved by doing the opposite aggregate functions, and instead of descending, we take ascending ontimes. */
create or replace view firstActs as select actname, gigid, min(ontime) 
                                    from (select * 
                                          from act natural join act_gig natural join gig 
                                          where gig.gigstatus = 'GoingAhead' AND act.actid = (SELECT actid 
                                                                                              FROM act_gig 
                                                                                              WHERE act_gig.gigid = gig.gigid 
                                                                                              ORDER BY act_gig.ontime ASC LIMIT 1)
                                         ) AS temp2 group by actname, gigid;


/*This is a trigger that checks every act_gig that is entered into the database. This trigger checks a few traits of a gig.
First we have a look at all acts that may present overlap violations, as found using the overlap function.
We count the number of gig overlap violations, and if there are any there is an overlap and hence an issue with the entered data.
Next we check if the act ends up going over on to the next day. If it does, we also return null, hence nothing being added to the database, and the rollback of the database. */
CREATE OR REPLACE FUNCTION validGigTime() RETURNS trigger AS $$
    DECLARE
        dateCheck TIMESTAMP;
        dur_as_interval INTERVAL;
        time_limit TIMESTAMP;
        gig_overlap_violations INTEGER;
        act_overlap_violations INTEGER;
    BEGIN
        SELECT gigdate FROM gig INTO dateCheck WHERE gig.gigID = NEW.gigID;
        SELECT make_Interval(mins => NEW.duration) INTO dur_as_interval;
        SELECT date(NEW.ontime) + '23:59:00'::time INTO time_limit;

        --Ensures no overlaps
        SELECT COUNT(*) INTO act_overlap_violations 
        FROM act_gig NATURAL JOIN gig 
        WHERE NEW.actID=act_gig.actID 
        AND gig.gigstatus='GoingAhead' 
        AND (NEW.ontime > act_gig.ontime 
             AND NEW.ontime < (act_gig.ontime + (SELECT make_Interval(mins => act_gig.duration)))
            );

        --Ensures no more overlaps
        SELECt COUNT(*) INTO gig_overlap_violations FROM gig NATURAL JOIN act_gig 
        WHERE gig.gigstatus='GoingAhead' AND act_gig.gigid = NEW.gigid AND (act_gig.ontime, (act_gig.ontime + (SELECT make_Interval(mins => act_gig.duration)))) OVERLAPS (NEW.ontime, (NEW.ontime + (SELECT make_Interval(mins => NEW.duration))));

        IF gig_overlap_violations > 0 OR act_overlap_violations > 0 THEN
            RETURN NULL;
        END IF;

        IF NEW.ontime + dur_as_interval > time_limit THEN
            RETURN NULL;
        END IF;

        RETURN NEW;

    END;
    $$ language plpgsql;

/*This makes the trigger act before the insert for each insert on to the table of act_gig. */
CREATE TRIGGER validAct BEFORE INSERT ON act_gig
    FOR EACH ROW 
    EXECUTE PROCEDURE validGigTime();

/*This takes in a gig to check if there are any gaps bigger than 20 within the timetable.
It does this by first creating a CTE that defines the correct order of acts within the gig (so long as the gig is going ahead).
With this dateOrderings CTE, we can now perform an inner join on itself, where we compare each row to the proceeding one. 
This creates an interesting and useful table where we can compare the ontime of the previous, and the ontime of the following.
Note: Maybe could have been done easier using Lead() and Lag().
We then make the check of if the difference between the end time (ontime+duration) of the first and the ontime of the second is more than 20.
If it is, we pick up on this, keeping count. If the count in the end is greater than 0, there is at least one gap, hence we return true. */
CREATE OR REPLACE FUNCTION gapsBiggerThan20(id INTEGER)
    RETURNS BOOLEAN 
    LANGUAGE plpgsql
    AS 
    $$ 
        DECLARE 
            x INTEGER;
        BEGIN
            WITH dateOrderings AS(
                SELECT *, ROW_NUMBER() OVER(ORDER BY act_gig.ontime) AS R 
                FROM act_gig NATURAL JOIN gig 
                WHERE (act_gig.gigid = id) AND (gig.gigstatus='GoingAhead')
            )
            SELECT COUNT(*) INTO x 
            FROM dateOrderings d1 INNER JOIN dateOrderings d2 ON d1.r = d2.r+1 
            WHERE (d1.ontime - (d2.ontime + (SELECT make_Interval(mins=>(d2.duration)))) > (SELECT make_Interval(mins=>20)));
            
            IF x >0 THEN 
                RETURN true; 
            END IF;
            RETURN false;
        END;
    $$;

/*This function just ensures that all of the gigs are checked for gaps.
Useful for checking the overall state of the database. */
CREATE OR REPLACE FUNCTION checkAllGaps()
    RETURNS BOOLEAN
    LANGUAGE plpgsql 
    AS
    $$ 
        DECLARE 
            x record;
        BEGIN
            FOR x IN (SELECT gigid FROM gig) LOOP
                IF (gapsBiggerThan20(x.gigid)) THEN
                    --RAISE NOTICE 'Error at 1';
                    RETURN true;
                END IF;
            END LOOP;
            RETURN false;
        END;
    $$; 

/*This checks that all acts are either before the gigdate, or if it is not on the same day as the gig.
This checks for all acts, useful for checking the overall state of the database. */
CREATE OR REPLACE FUNCTION actFailDateCheck()
    RETURNS BOOLEAN 
    LANGUAGE plpgsql
    AS 
    $$ 
        BEGIN 
            IF (SeLECT COUNT(*) 
                FROM act_gig JOIN gig ON act_gig.gigid = gig.gigid 
                WHERE gig.gigstatus='GoingAhead' 
                AND (act_gig.ontime < gigdate OR date(act_gig.ontime) > date(gigdate))) != 0 THEN 
                    --RAISE NOTICE 'Error at 2';
                    RETURN true;
            END IF;
            RETURN false;
        END;
    $$;

/*This checks that if an act has multiple gigs at different venues, then it must have at least 20 minutes between the end time and when it is supposed to arrive.
This accounts for acts not being able to play at multiple gigs at the same time, and ensures they have enough time to travel.
The way it enforces this is with a similar date orderings, ordering actOrder by its ontime. 
It then proceeds to perform an inner join, on each subsequent entry, on the conditions that the gig is different, and the venue is different. */
CREATE OR REPLACE FUNCTION multiGigFailActs(id INTEGER)
    RETURNS BOOLEAN 
    LANGUAGE plpgsql
    AS 
    $$  
        DECLARE 
            actsInGigs INTEGER;
        BEGIN 
            WITH actOrder AS(
                SELECT *, ROW_NUMBER() OVER(ORDER BY act_gig.ontime) AS R 
                FROM act_gig NATURAL JOIN gig 
                WHERE act_gig.actid = id AND (gig.gigstatus='GoingAhead')
            )
            SELECT * INTO actsInGigs 
            FROM actOrder a1 INNER JOIN actOrder a2 on a1.r=a2.r+1
            WHERE ((a1.gigid != a2.gigid) 
            AND (a1.venueid != a2.venueid)
            AND (a1.ontime - (a2.ontime + (SELECT make_Interval(mins=>(a2.duration)))) 
            < (SELECT make_Interval(mins=>20))));
        
            IF actsInGigs != 0 THEN
                RETURN true;
            END IF;
            RETURn false;
        END;
    $$;

/*This simply checks that all acts can make it to all gigs, using the function above to ensure this.
Useful for checking the overall state of the database. */
CREATE OR REPLACE FUNCTION checkAllActsGig()
    RETURNS BOOLEAN
    LANGUAGE plpgsql 
    AS
    $$ 
        DECLARE 
            x record;
        BEGIN
            FOR x IN (SELECT actid FROM act) LOOP
                IF (multiGigFailActs(x.actid)) THEN
                    --RAISE NOTICE 'Error at 3';
                    RETURN true;
                END IF;
            END LOOP;
            RETURN false;
        END;
    $$; 

/*This checks that if there is multiple gigs occuring on the same day at the same venue, that there is at least a 3 hour time between each of the gigs. 
This is enforced in a similar manner to the ones above, defining a gigOrder, which has a start and an end time for each gig, ordering by its start time.
Then we use the inner join schenanigans to check that the proceeding gig that if its the same venue we must have 3 hours between it and the next one. */
CREATE OR REPLACE FUNCTION multiGigFailVenues(id INTEGER)
    RETURNS BOOLEAN 
    LANGUAGE plpgsql 
    AS 
    $$ 
        DECLARE 
            gigsInVenues INTEGER;
        BEGIN 
            WITH gigOrder AS(                                                 
            select distinct gig.gigId, gig.venueId, gig.gigdate AS starttime, 
                        (select (act_gig.ontime + make_Interval(mins=>act_gig.duration)) 
                         from act_gig 
                         where act_gig.gigid = gig.gigid 
                         order by act_gig.ontime desc limit 1
                        ) AS endtime,
                        ROW_NUMBER() OVER(ORDER BY gig.gigdate) AS R 
            from gig join act_gig on gig.gigid = act_gig.gigid 
            WHERE gig.venueid = id AND gig.gigstatus='GoingAhead'
            )
            SELECT * INTO gigsInVenues 
            FROM gigOrder g1 INNER JOIN gigOrder g2 on g1.r=g2.r+1 
            WHERE (g1.gigid != g2.gigid) 
            AND ((g1.starttime - g2.endtime)) < (SELECT make_Interval(hours=>3));

            IF gigsInVenues != 0 THEN
                --RAISE NOTICE 'Error at 4';
                RETURN true;
            END IF;
            RETURN false;
        END;
    $$;

/*This simply checks that all venues can support all gigs, using the function above to ensure this.
Useful for checking the overall state of the database. */
CREATE OR REPLACE FUNCTION checkAllVenues()
    RETURNS BOOLEAN
    LANGUAGE plpgsql 
    AS
    $$ 
        DECLARE 
            x record;
        BEGIN
            FOR x IN (SELECT venueid FROM venue) LOOP
                IF (multiGigFailVenues(x.venueid)) THEN
                    RETURN true;
                END IF;
            END LOOP;
            RETURN false;
        END;
    $$; 

/*This is a small check to ensure that the first act in a gig is the same as the last act in a gig. This makes use of the firstActs view. */
CREATE OR REPLACE FUNCTION firstInGig()
    RETURNS BOOLEAN
    LANGUAGE plpgsql
    AS
    $$ 
        DECLARE 
            numNotFirst INTEGER;
        BEGIN 
            select COUNT(*) INTO numNotFirst from firstActs natural join gig where firstActs.min != gig.gigdate;
            IF numNotFirst != 0 THEN 
                --RAISE NOTICE 'Error at 5';
                RETURN true; 
            END IF;
            RETURN false;
        END;
    $$;

/*The following is how I went through each condition and ensure that they were enforced. This was where I checked each one for each test, and ticked it off.
This was checking each constraint for option2 so that the state of the database would be maintained correctly.  */

-- * There should be no overlap between acts at a gig (although one act can start as soon as the
-- previous act has finished, e.g. it’s fine if act 1 finishes at 20:30 and act 2 starts at 20:30).

-- Covered by the trigger validGigTimes

-- * No gig beyond 11:59 each day

-- Covered by the trigger validGigTimes

-- • Acts cannot perform in multiple gigs at the same time.
-- • Acts can perform multiple times at the same gig (e.g., a first half, then an interval, then a
-- second half).

-- Checked by primary key for actgig being actid, gigid and ontime

-- • Acts can perform multiple gigs on the same day (provided it’s not at the same time) but
-- need a 20-minute gap to travel between venues (all venues are close together, and don’t
-- require different travelling times).

-- Checked by checkAllActsGig() and multiGigFailacts()
-- If checkAllActsGig() gives true then an act is performing at another gig without a 20 min gap

-- • Venues should not be used by multiple gigs at the same time.
-- • Venues can be used by multiple gigs on the same day (provided it’s not the same time) but
-- need a three-hour gap between gigs (so that staff can tidy the venue).

-- Checked by multiGigFailVenues()
-- If multiGigFailVenues() gives true then there is not a 3 hour gap between gigs at the same venue

-- • There should be no more than 20 minutes interval (gap) in a gig line-up.

-- Checked by checkAllGaps() and gapsBiggerThan20(id)
-- If checkAllGaps() gives true then there is a gap of more than 20 mins

-- • Acts cannot start before the date/time of a gig.

-- Checked by actFailDateCheck()
-- If actFailDateCheck() gives true then either not on the same day, or act starts before first act (gigdate)

-- • The first act at the gig must start at the same time as the date/time of the gig.

-- Checked by firstInGig

/*This is the function called in option2. This takes all of the constraint functions previously implemented and returns a value associated with each.
This was primarily done for debugging, as otherwise a large statement of ORs could have been used.*/
 CREATE OR REPLACE FUNCTION gigCheck() 
    RETURNS INTEGER
    LANGUAGE plpgsql
    AS
    $$
        BEGIN 
            IF checkAllActsGig() THEN
                RETURN 1; --CHECKED
            ELSIF multiGigFailVenues() THEN
                RETURN 2; --CHECKED
            ELSIF checkAllGaps() THEN
                RETURN 3; --CHECKED
            ELSIF actFailDateCheck() THEN
                RETURN 4; --CHECKED
            ELSIF firstInGig() THEN
                RETURN 5; --CHECKED
            ELSE 
                RETURN 0;
            END IF;
        END;
    $$;

/*To 'buy' a ticket, certain checks have to be made. As this is a basic procedure, this can be called and only if the conditions are met, we can insert into ticket.
These conditions we tackle are:
- There are tickets avaliable to buy, as defined by the capacity of the venue being attended.
- The gig is GoingAhead and not Cancelled.
- The price type selected exists within the database.
If any of these conditions failed, then it is considered a fail, and the ticket is not inserted. This maintains the state of the database before and after the transaction.*/
CREATE OR REPLACE PROCEDURE option3(id INTEGER, nme VARCHAR(100), email VARCHAR(100), ticktype VARCHAR(2))
    LANGUAGE plpgsql 
    AS 
    $$ 
        BEGIN 
            IF (SELECT COUNT(*) 
                FROM ticket 
                WHERE ticket.gigID=id) < (SELECT capacity 
                                            FROM gig JOIN venue ON gig.venueid = venue.venueid 
                                            WHERE gig.gigID = id)
                AND (SELECT gigstatus FROM gig WHERE gig.gigid = id)='GoingAhead'
                THEN 
                    IF ((SELECT COUNT(*) 
                         FROM gig_ticket 
                         WHERE gig_ticket.gigID=id AND gig_ticket.pricetype = ticktype) != 0
                       ) THEN 
                        INSERT INTO ticket VALUES (DEFAULT, id, tickType, (SELECT price 
                                                                           FROM gig_ticket 
                                                                           WHERE gig_ticket.gigID=id AND gig_ticket.pricetype = ticktype
                                                                          ), nme, email);
                    END IF;
            END IF;
        EnD;
    $$;

/*This function is the awkward one that both affects the database and returns a value. The value returned is dependent on the impact of the deletion that occurs.
The deletion is a simple delete statement that deletes the id specified (through a search to determine the actid from the name). 
The conditions that we now check to see if we need to cancel the gig are thus:
- If the act is a headline act, we must cancel the gig (condition1)
- If the act is the first act, we must cancel the gig (condition2) Note: this is because it violates the specification that the first act in the gig has the same ontime as gigdate.
- If when we have deleted the act, there is a gap greater than 20 mins between the acts. (Use from function in option2)
This works out that we do a simple or statement of all of the conditions. If it is the case that there is a violation of a condition,
Then we proceed to update the gig to be cancelled, and then set the cost to be 0. 
Then we return 1 to indicate to the java function that the program should return all of the customers that have been affected, dealt with in a seperate select query.
Otherwise we return 0, to indicate that we rteturn null.*/
CREATE OR REPLACE FUNCTION option4(id INTEGER, actNme VARCHAR(100))
    RETURNS INTEGER
    LANGUAGE plpgsql
    AS
    $$
        DECLARE 
            deleteID INTEGER;
            condition1 BOOLEAN;
            condition2 BOOLEAN;
        BEGIn 
            SELECT actid INTO deleteID FROM act WHERE act.actname=actNme;
            SELECT EXISTS(SELECT * 
                          FROM headlines 
                          WHERE headlines.gigid=id AND headlines.actname=actNme
                         ) INTO condition1;

            SELECT EXISTS(SELECT * 
                          FROM firstActs 
                          WHERE firstActs.gigid=id AND firstActs.actname=actNme
                         ) INTO condition2;

            DELETE FROM act_gig WHERE act_gig.gigID = id AND act_gig.actID = deleteID;

            IF checkAllGaps() OR condition1 OR condition2 THEN 
                UPDATE gig SET gigstatus = 'Cancelled' WHERE gig.gigId = id;
                UPDATE ticket SET cost = 0 WHERE ticket.gigID = id;
                REtURN 1;
            ELSE
                RETURN 0;
            END IF;
        END;
    $$;

/*This is the function that is used for option5. This particularly performs the calculations that are required. It first goes and declares a large number of variables to store each attribute.
Then we successively fill these values with useful information.
cost1: this refers to the sum of all acts fees from the gig in question.
cost2: this refers to the hirecost of the venue (requiring a join to accquire)
saved: this refers to the number of tickets purchased and the summed cost of each, effectively the amount of money made so far. If no tickets have been sold, it defaults to 0 (through an if statement rather than coalesce).
Aprice: this refers to the adult fee for the gig, however if this is 0 (as in the gig is free), then we would end up having to return infinite money, 
so here a 0 value is returned as the final result, as its the only thing that makes some sense to return, since the runners likely aren't trying to profit.
final: this refers to the final value to be returned. The way this is calculated is with the upper value of the total money needed to make, divided by the adult fee.
This gives the number of tickets that is needed to sell.*/
CREATE OR REPLACE FUNCTION summy(id INTEGER)
    RETURNS INTEGER 
    LANGUAGE plpgsql
    AS 
    $$
        DECLARE
            cost1 INTEGER;
            cost2 INTEGER;
            saved INTEGER;
            Aprice INTEGER;
            final INTEGER;
        BEGIN 
            SELECT SUM(actfee) INTO cost1 FROM act_gig WHERE gigid=id;
            SELECT hirecost INTO cost2 FROM gig JOIN venue ON gig.venueid = venue.venueid WHERE gigid=id;

            IF (SELECT COUNT(*) FROM ticket WHERE gigid=id)=0 THEN
                SELECT 0 INTO saved;
            ELSE 
                SELECT SUM(cost) INTO saved FROM ticket WHERE gigid=id;
            END IF;

            SELECT price INTO Aprice FROM gig_ticket WHERE gigID=id AND pricetype='A';
            IF Aprice = 0 THEN
                RETURN 0; --Case if the event is free
            END IF;

            SELECT CEILING((cost1+cost2-saved)/Aprice) INTO final; 
            RETURN final;
        END;
    $$;

/*For option 6, it required a break down of what is needed, seperating it into 4 crucial steps.
The goal of option 6 is to get the total number of tickets sold for each year (headline acts), for each act, as well as the total for each act.
We start off creating a CTE that gathers the headline actname, the year (extracted to be a string) and the number of titckets for each year (where the gig was not cancelled).
This CTE shows us the number of tickets that each headline act sold (regardless of year). (Headline view does alot of heavy lifting)

Our next step has us use the aggregate function of tickets sold each year, using the group by to group together all acts of the same actname, and the same year, summing up how many tickets sold.
This condenses our previous table into something more usefulm as it is nearly everything that we want for our answer. The only thing missing is the orderings and the totals for each.

Our next step enables the totals to be added. This is done through a union, which joins two tables together. We use the just made CTE, and combine them together with another select query that 
replaces all years with 'Total', and finds the total sold over all year for each act that headlined. As the two tables have the same columns, we can union easily on them, the values being naturally appended.
This creates all of the data that we need, but now we have to order it.

For the final step, we order the result with one more select statement, which joins the totals CTE with an invisible table that places the total value for that act in every single entry. 
This then is used by the alias of x, which we can then order by for our final result, ordering by the totals, then the actname, then the years.
This give us our final answer that we can return.*/
CREATE OR REPLACE FUNCTION option6()
    RETURNS TABLE (actname VARCHAR(100), year VARCHAR(10), totalticketssold BIGINT)
    LANGUAGE plpgsql 
    AS 
    $$ 
        BEGIN
            RETURN QUERY
            WITH tixSoldPerGig AS (
                select headlines.actname, extract(year from max)::VARCHAR(10) AS year, (SELECT COUNT(*) 
                                                                              FrOM gig NATURAL JOIN ticket 
                                                                              WHERE gig.gigstatus='GoingAhead' 
                                                                              AND ticket.gigid=headlines.gigid
                                                                             ) AS totalticketssold 
                FROM headlines
            ),

            tixSoldPerYear AS (
                SELECT tixSoldPerGig.actname, tixSoldPerGig.year, sum(tixSoldPerGig.totalticketssold)::BIGINT AS totalticketssold 
                FROM tixSoldPerGig 
                GROUP BY tixSoldPerGig.actname, tixSoldPerGig.year
            ),

            totals AS (
                SELECT * 
                FROM tixSoldPerYear UNION (SELECT tixSoldPerYear.actname, 'Total' AS year, SUM(tixSoldPerYear.totalticketssold)::BIGINT 
                                           FROM tixSoldPerYear 
                                           gROUP BY tixSoldPerYear.actname
                                          )
            )
            select totals.actname, totals.year::VARCHAR(10), totals.totalticketssold as totalticketssold
            from totals join (select totals.actname, totals.totalticketssold 
                                from totals where totals.year='Total') as x on totals.actname = x.actname 
                                where totals.totalticketssold != 0 
                                order by x.totalticketssold, totals.actname, totals.year; 
        END;
    $$;

/*For option7, it took a similar approach to option6, however it required less CTEs building on themselves, and more the careful joining of two tables.
The goal for option7 is to produce a table that gives the customers that attended headline events of specific acts. The methodology for this was that
we only want to display the customers that have attended every single headline event in all years. As years are unique, we can assume that if the customer has attended
the same number of headline acts as there have been headline acts for a specific act, we can assume that customer has been to them all.

Hence the way we can implement this is creating two tables, of the headline acts that the customer has attended, and headline acts that acts have had.
We start with g1 (I got tired of having to write the really long names), which is a table that counts the number of headline events that the customer has attended for a given act. 
This table makes big use of the headline view, counting the distinct years that the customer had attended a headline act in.

We follow up with g2, that is the number of years that an act has had a headline act in. This was far easier, as it simply counted distinct years that there was a headline act in.

After creating these CTEs, we can create our final query, which makes use of another invisible column to order it effectively. Firstly we gather the data from a left join between
g2 and g1, leaving a number of null spots for acts with no frequent customers. We join on the actname, under the condition that the two share the same counts.
We can replace these nulls with a '[None]' as instructed using a coalesce. We then add an invisible column, which counts the number of headline acts the customer has gone to overall for that specific act.
Finally we have our query to return, which gives our final answer in the correct order. */
CREATE OR REPLACE FUNCTION option7()
    RETURNS TABLE (actname VARCHAR(100), customer VARCHAR(100))
    LANGUAGE plpgsql 
    AS
    $$
        BEGIN
            RETURN QUERY
            WITH g1 AS (
                select distinct a2.actname, b2.customername, (select count(*) 
                                                        from (select distinct extract(year from max), customername 
                                                              from headlines a1 natural join ticket b1 
                                                              where a1.actname=a2.actname and b1.customername=b2.customername
                                                             ) as temp5
                                                       ) 
                from headlines a2 natural join ticket b2
            ),

            g2 AS (
                select distinct b2.actname, (select count(*) 
                                          from (select distinct extract(year from max) 
                                                from headlines b1 
                                                where b1.actname=b2.actname
                                               ) as temp6
                                         ) 
                from headlines b2
            )
            select temp7.actname, temp7.customername 
            from (select g2.actname, COALESCE(customername, '[None]') AS customername, (select count(*) 
                                                                                            from headlines natural join ticket 
                                                                                            where ticket.customername = g1.customername 
                                                                                            and headlines.actname = g1.actname
                                                                                            ) AS invis
                    from g2 left join g1 on g1.actname = g2.actname 
                    and g1.count = g2.count
                    ) as temp7
            ORDER BY actname, invis DESC;
        END;
    $$;

/*Fortunately option8 is far easier than the previous two, as we try to find out the tickets required for an event to be economically feasible.
My mathematical interpretation of economically feasible was:
average ticket cost * capacity of venue >= fee of the act + the venue cost 
With this deduction, the steps were fairly easy. Firstly we use the aggregate function avg to find the average of all of the costs of tickets.
Once we have this average, we can reuse it, where we return our query of the venue in question, the act in question and the calculation for minimum.
We gather this from a cross join of both venue and act, which then uses the condition that the combination of act and venue is economically feasible.
The way to find the minimum number was to treat the >= as a =, and rearranging we can find that the formula is:
venue cost + fee of the act / average
Finally we can order simply by the tickets required and the venue name.*/
CREATE OR REPLACE FUNCTION option8()
    RETURNS TABLE (venuename VARCHAR(100), actname VARCHAR(100), ticketsrequired INTEGER)
    LANGUAGE plpgsql
    AS 
    $$
        DECLARE 
            average FLOAT;
        BEGIN 
            select avg(cost) INTO average FROM gig join ticket on gig.gigid=ticket.gigid where gigstatus='GoingAhead';

            RETURN QUERY 
                select venue.venuename, act.actname, CEILING((act.standardfee+venue.hirecost)/average)::INTEGER AS ticketsrequired 
                from venue cross join act 
                where average*(venue.capacity) >= act.standardfee + venue.hirecost 
                ORDER BY venuename, ticketsrequired DESC;
        END;
    $$;

/*Used for testing within the sql interface. */
-- CREATE OR REPLACE PROCEDURE testing()
--     LANGUAGE plpgsql
--     AS 
--     $$
--         DECLARE 
--             id INTEGER;
--             hellyeah BOOLEAN;
--         BEGIN 
--             INSERT INTO gig VALUES(DEFAULT, 1, 'testtit', '2022-02-09 12:15:00', 'GoingAhead');
--             SELECT gigid INTO id FROM gig WHERE venueid=1 AND gigtitle='testtit'; 
--             INSERT INTO act_gig VALUES(1, id, 29000, '2022-02-09 12:15:00', 5);
--             INSERT INTO act_gig VALUES(1, id, 29000, '2022-02-09 12:35:00', 5);
--             INSERT INTO act_gig VALUES(3, id, 1000, '2022-02-09 12:45:00', 5);
--             SELECT * INTO hellyeah FROM gigCheck();
--             RAISE NOTICE 'The result is: %', hellyeah;
--             IF hellyeah THEN
--                 COMMIT;
--             ELSE 
--                 ROLLBACK;
--             END IF;
--         END;
--     $$;